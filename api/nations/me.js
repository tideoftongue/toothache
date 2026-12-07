import { Hono } from 'hono';
import { authMiddleware } from '../../lib/middleware';

const app = new Hono();

app.get('/api/nations/me', authMiddleware, async (c) => {
  const supabase = c.get('supabase');
  const session = c.get('session');

  const { data: nation, error } = await supabase
    .from('nations')
    .select('*')
    .eq('user_id', session.user.id)
    .single();

  if (error) {
    if (error.code === 'PGRST116') {
      return c.json({ error: 'You have not created a nation yet.' }, 404);
    }
    return c.json({ error: error.message }, 500);
  }

  return c.json(nation);
});

export default app;