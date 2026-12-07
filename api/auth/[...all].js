// vercel serverless entry point for `betterauth`
import { handle } from 'hono/vercel';
import { app } from '../../index.js';

export default handle(app);
