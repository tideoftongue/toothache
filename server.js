import { serve } from '@hono/node-server';
import { app } from './index.js';

const port = 3000;

serve({ fetch: app.fetch, port }, (info) => {
  console.log(`API server running on http://localhost:${info.port}`);
});
