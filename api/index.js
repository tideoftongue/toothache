import { app } from '../index.js';

export default {
  fetch(request) {
    const requestUrl = new URL(request.url);
    const routePath = requestUrl.searchParams.get('__hono_path');

    if (routePath === null) return app.fetch(request);

    requestUrl.searchParams.delete('__hono_path');
    requestUrl.pathname = routePath ? `/api/${routePath}` : '/api';
    return app.fetch(new Request(requestUrl, request));
  },
};