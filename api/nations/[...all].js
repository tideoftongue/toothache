// vercel serverless entry point for `nations`
import { handle } from 'hono/vercel';
import { app } from '../../index.js';

export default handle(app);