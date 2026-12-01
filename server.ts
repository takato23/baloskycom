import 'dotenv/config';
import express from 'express';
import path from 'path';
import fs from 'fs';
import cors from 'cors';
import helmet from 'helmet';
import apiRouter from './src/server/routes/api.js';
import db from './src/server/db.js';

const app = express();
const isProduction = process.env.NODE_ENV === 'production';
const isVercel = Boolean(process.env.VERCEL);
const configuredAppUrl = process.env.APP_URL?.trim();
const allowedOrigins = new Set<string>();

if (configuredAppUrl) {
  try {
    allowedOrigins.add(new URL(configuredAppUrl).origin);
  } catch (error) {
    console.warn('[server] Invalid APP_URL, skipping CORS allowlist entry:', error);
  }
}

const isAllowedOrigin = (origin?: string) => {
  if (!origin) return true;
  if (allowedOrigins.has(origin)) return true;
  if (!isProduction && /^https?:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/i.test(origin)) return true;
  return false;
};

app.set('trust proxy', isProduction ? 1 : false);

app.use(helmet({
  contentSecurityPolicy: false,
  crossOriginEmbedderPolicy: false
}));

app.use(cors({
  origin(origin, callback) {
    if (isAllowedOrigin(origin)) return callback(null, true);
    return callback(new Error('Origin not allowed by CORS'));
  }
}));
app.use(express.json({ limit: '1mb' }));

// API Routes
app.get('/api/health', (req, res) => {
  res.json({ status: 'ok' });
});

app.use('/api', apiRouter);

// ────────────────────────────────────────────────────────────────────────────
// Balosky public home: serve the original static Delirio landing at `/`.
// The React home experiments remain available from SPA routes such as
// `/home-preview`, but the public index starts from the live balosky.com base.
// These routes must be registered before the Vite middleware so the raw HTML
// wins over the SPA shell in development.
// ────────────────────────────────────────────────────────────────────────────
const PUBLIC_DIR_DEV = path.join(process.cwd(), 'public');
const PUBLIC_DIR_PROD = path.join(process.cwd(), 'dist');
const publicDir = process.env.NODE_ENV === 'production' ? PUBLIC_DIR_PROD : PUBLIC_DIR_DEV;
const delirioHtmlPath = path.join(publicDir, 'delirio.html');

const serveDelirio = (_req: express.Request, res: express.Response) => {
  res.setHeader('Cache-Control', 'no-store');
  res.sendFile(delirioHtmlPath, (err) => {
    if (err) {
      console.error('[delirio] sendFile error:', err);
      if (!res.headersSent) res.status(500).send('Delirio HTML not found');
    }
  });
};

if (!isVercel) {
  app.get('/', serveDelirio);
  app.get('/delirio', serveDelirio);
  app.get('/balosflix', (_req, res) => res.redirect(308, '/btv'));
}

// Post-checkout pages (served as static HTML in dev via express.static; in prod
// we need explicit routes because app.get('*') falls through to dist/index.html).
const servePage = (file: string) => (_req: express.Request, res: express.Response) => {
  res.setHeader('Cache-Control', 'no-store');
  res.sendFile(path.join(publicDir, file), (err) => {
    if (err) {
      console.error(`[${file}] sendFile error:`, err);
      if (!res.headersSent) res.status(500).send(`${file} not found`);
    }
  });
};
if (!isVercel) {
  app.get('/pago-exitoso', servePage('pago-exitoso.html'));
  app.get('/pago-pendiente', servePage('pago-pendiente.html'));
  app.get('/pago-fallido', servePage('pago-fallido.html'));
  app.get('/club', servePage('club.html'));
  app.get('/privacidad', servePage('privacidad.html'));
  app.get('/terminos', servePage('terminos.html'));
  // Gemelo (app de iOS + Mac): landing, privacidad, soporte y descarga del DMG.
  app.get('/gemelo', servePage('gemelo/index.html'));
  app.get('/gemelo/privacidad', servePage('gemelo/privacidad.html'));
  app.get('/gemelo/privacy', servePage('gemelo/privacy.html'));
  app.get('/gemelo/soporte', servePage('gemelo/soporte.html'));
  app.get('/gemelo/descargar', (_req, res) => res.redirect(302, '/gemelo/Gemelo.dmg'));
}

// ────────────────────────────────────────────────────────────────────────────
// /productora — OG tags propios inyectados server-side.
// Los crawlers de WhatsApp/Slack/Twitter NO ejecutan JS, así que el
// <PageMeta> del cliente no alcanza: cuando alguien comparte el link a un
// cliente, la preview mostraba la card genérica del sitio creator. Acá
// servimos el mismo index.html del SPA pero con title/og:*/twitter:*
// reescritos para la landing comercial.
// (En Vercel este route no corre — ver guards isVercel más abajo — pero el
// hosting actual es el Express server, igual que `/` con delirio.html.)
// ────────────────────────────────────────────────────────────────────────────
let viteRef: { transformIndexHtml(url: string, html: string): Promise<string> } | null = null;

type RouteOgMeta = {
  title: string;
  description: string;
  url: string;
  /** Archivo de OG image en /public (reemplaza og-card.jpg). */
  ogImage?: string;
};

const PRODUCTORA_META: RouteOgMeta = {
  title: 'BLSK. — video para marcas',
  description:
    'La productora de Santi Balosky: 234K seguidores y piezas de hasta 5.5M de views. Spots, trailers y piezas con IA que enganchan en segundos y se entienden sin sonido.',
  url: 'https://balosky.com/productora',
  ogImage: 'og-blsk-productora.jpg',
};

const REEL_META: RouteOgMeta = {
  title: 'Showreel — Santi Balosky, creativo IA',
  description:
    'El reel: spots, campañas y piezas con IA en un minuto. Si te cierra el tono, hablamos.',
  url: 'https://balosky.com/reel',
  // `/reel` no entró en el rebrand: sigue firmado como BALOSKY, así que
  // conserva el card naranja. Ver docs/blsk-marca.md.
  ogImage: 'og-productora.jpg',
};

function injectRouteOg(html: string, meta: RouteOgMeta): string {
  let out = html
    .replace(/<title>[^<]*<\/title>/, `<title>${meta.title}</title>`)
    .replace(
      /(<meta\s+name="description"[\s\S]*?content=")[^"]*(")/,
      `$1${meta.description}$2`,
    )
    .replace(/(property="og:title" content=")[^"]*(")/, `$1${meta.title}$2`)
    .replace(
      /(<meta\s+property="og:description"[\s\S]*?content=")[^"]*(")/,
      `$1${meta.description}$2`,
    )
    .replace(/(property="og:url" content=")[^"]*(")/, `$1${meta.url}$2`)
    .replace(/(property="og:image:alt" content=")[^"]*(")/, `$1${meta.title}$2`)
    .replace(/(name="twitter:title" content=")[^"]*(")/, `$1${meta.title}$2`)
    .replace(
      /(name="twitter:description" content=")[^"]*(")/,
      `$1${meta.description}$2`,
    );
  if (meta.ogImage) out = out.replace(/og-card\.jpg/g, meta.ogImage);
  // Canonical correcto por ruta: si ya hay un <link rel="canonical">, lo
  // reescribe; si no, lo inserta después del og:url.
  if (/<link\s+rel="canonical"/.test(out)) {
    out = out.replace(/(<link\s+rel="canonical"\s+href=")[^"]*(")/, `$1${meta.url}$2`);
  } else {
    out = out.replace(
      /(<meta\s+property="og:url"[^>]*>)/,
      `$1\n    <link rel="canonical" href="${meta.url}" />`,
    );
  }
  return out;
}

const serveSpaWithOg = (meta: RouteOgMeta): express.RequestHandler => async (req, res, next) => {
  try {
    const htmlPath =
      process.env.NODE_ENV === 'production'
        ? path.join(process.cwd(), 'dist', 'index.html')
        : path.join(process.cwd(), 'index.html');
    let html = await fs.promises.readFile(htmlPath, 'utf-8');
    if (process.env.NODE_ENV !== 'production' && viteRef) {
      html = await viteRef.transformIndexHtml(req.originalUrl, html);
    }
    res.setHeader('Content-Type', 'text/html');
    res.setHeader('Cache-Control', 'no-store');
    res.send(injectRouteOg(html, meta));
  } catch (error) {
    console.error(`[og:${meta.url}] html error:`, error);
    next();
  }
};

if (!isVercel) {
  app.get('/productora', serveSpaWithOg(PRODUCTORA_META));
  app.get('/reel', serveSpaWithOg(REEL_META));
}

const isPotentialPaidAssetPath = (pathname: string) =>
  pathname.startsWith('/uploads/') || pathname.startsWith('/audio/') || pathname.startsWith('/videos/');

const shouldBlockDirectAsset = async (pathname: string) => {
  if (!isPotentialPaidAssetPath(pathname)) return false;

  const protectedMedia: any = await db.prepare(`
    SELECT id, isLocked, isMemberOnly, publicFrom
    FROM media
    WHERE mediaUrl = ?
    LIMIT 1
  `).get(pathname);

  if (protectedMedia) {
    const publicFromMs = protectedMedia.publicFrom ? new Date(protectedMedia.publicFrom).getTime() : null;
    const earlyOnly = publicFromMs !== null && publicFromMs > Date.now();
    if (protectedMedia.isLocked || protectedMedia.isMemberOnly || earlyOnly) return true;
  }

  const paidProduct: any = await db.prepare(`
    SELECT id
    FROM products
    WHERE fileUrl = ? AND active = 1
    LIMIT 1
  `).get(pathname);

  return Boolean(paidProduct);
};

const protectedAssetGuard: express.RequestHandler = async (req, res, next) => {
  if (req.method !== 'GET' && req.method !== 'HEAD') return next();

  try {
    const pathname = decodeURIComponent(req.path);
    if (await shouldBlockDirectAsset(pathname)) {
      res.setHeader('Cache-Control', 'no-store');
      return res.status(403).json({
        error: 'protected_asset',
        detail: 'Usá el link de descarga firmado.'
      });
    }
  } catch (error) {
    console.error('[protected-assets] guard error:', error);
    return res.status(500).json({ error: 'asset_guard_error' });
  }

  return next();
};

app.use(protectedAssetGuard);

// Expose the wire-up script and other /public files directly in dev.
// (In production, Vite copies /public into /dist, so the dist static handler
// below already serves them.)
if (process.env.NODE_ENV !== 'production') {
  app.use(express.static(PUBLIC_DIR_DEV, { index: false }));
}

// En producción self-hosted los estáticos de dist tienen que montarse ACÁ,
// antes del guard de DIRECT_FILE_RX de más abajo: si van después, ese guard
// contesta 404 a todo lo que termine en .svg/.jpg/.png/.webp y se cae cada
// imagen del sitio. En Vercel esto no pasa porque `{"handle":"filesystem"}`
// de vercel.json sirve dist/ antes de llegar a la función.
if (process.env.NODE_ENV === 'production' && !isVercel) {
  app.use(express.static(path.join(process.cwd(), 'dist')));
}

// Vite middleware for development (conditional setup below)
let viteLocked = false;

async function setupVite() {
  if (viteLocked || process.env.NODE_ENV === 'production') return;
  viteLocked = true;

  const { createServer: createViteServer } = await import('vite');
    const vite = await createViteServer({server: { middlewareMode: true },
    appType: 'spa',
  });
  viteRef = vite;
  app.use(vite.middlewares);
}

// Any path under /uploads/, /audio/, /videos/ or that ends in a media-ish
// extension must NOT fall through to the SPA. If it didn't match the static
// handler above (file missing, wrong case, whatever), return a proper 404
// instead of serving index.html — otherwise the React router renders
// NotFound on routes that were supposed to be direct file fetches, and the
// user sees "Tal vez moví la página..." when clicking a broken MP3.
const DIRECT_FILE_RX = /\.(mp3|wav|m4a|ogg|flac|mp4|mov|webm|jpg|jpeg|png|gif|webp|svg|avif|pdf|zip|dmg)$/i;
app.use((req, res, next) => {
  if (req.method !== 'GET' && req.method !== 'HEAD') return next();
  if (
    req.path.startsWith('/uploads/') ||
    req.path.startsWith('/audio/') ||
    req.path.startsWith('/videos/') ||
    DIRECT_FILE_RX.test(req.path)
  ) {
    return res.status(404).json({ error: 'file_not_found', path: req.path });
  }
  return next();
});

// Fallback SPA de producción. Los estáticos ya se montaron más arriba.
if (process.env.NODE_ENV === 'production' && !isVercel) {
  const distPath = path.join(process.cwd(), 'dist');
  app.get('*', (req, res) => {
    res.sendFile(path.join(distPath, 'index.html'));
  });
}

// Initialize Vite for development
if (process.env.NODE_ENV !== 'production' && !process.env.VERCEL) {
  setupVite().catch(err => console.error('Vite setup error:', err));
}

// For local development
if (!process.env.VERCEL) {
  const PORT = Number(process.env.PORT) || 3000;
  app.listen(PORT, '0.0.0.0', () => {
    console.log(`Server running on http://localhost:${PORT}`);
  });
}

export default app;
