// better auth catch-all for user interactions
import { Hono } from 'hono';
import { cors } from 'hono/cors';
import { auth } from './lib/auth.js';
import { authMiddleware } from './lib/middleware.js';
import { requireAdmin } from './lib/requireadmin.js';
import { supabaseAdmin } from './lib/supabase.js';

export const app = new Hono();
const allowedOrigins = [...new Set([
  process.env.APP_URL?.replace(/\/$/, ''),
  'http://localhost:5173',
  'http://localhost:3000',
].filter(Boolean))];

// brug
app.use(
  '/api/*',
  cors({
    origin: allowedOrigins,
    allowHeaders: ['Content-Type', 'Authorization'],
    allowMethods: ['POST', 'GET', 'PUT', 'PATCH', 'DELETE', 'OPTIONS'],
    credentials: true,
  })
);

// mounts better auth onto hono
app.on(['POST', 'GET'], '/api/auth/**', (c) => auth.handler(c.req.raw));

// queries require auth, managed through middleware to access supabase
app.use('/api/nations', authMiddleware);
app.use('/api/nations/*', authMiddleware);

app.use('/api/map', authMiddleware);
app.use('/api/map/*', authMiddleware);

app.use('/api/shop', authMiddleware);
app.use('/api/shop/*', authMiddleware);

app.use('/api/diplomacy', authMiddleware);
app.use('/api/diplomacy/*', authMiddleware);

app.use('/api/admin', requireAdmin);
app.use('/api/admin/*', requireAdmin);

// list the caller's nations
app.get('/api/nations', authMiddleware, async (c) => {
  const supabase = c.get('supabase');
  const { data, error } = await supabase.from('nations').select('*');

  if (error) {
    console.error('error: ', error.message);
    return c.json({ error: error.message }, 500);
  }

  return c.json(data);
});

app.get('/api/nations/me', authMiddleware, async (c) => {
  const supabase = c.get('supabase');
  const session = c.get('session');

  const { data: nation, error } = await supabase
    .from('nations')
    .select('*')
    .eq('user_id', session.user.id)
    .single();

  if (error) {
    if (error.code === 'PGRST116')
      return c.json({ error: 'You have not created a nation yet.' }, 404);
    return c.json({ error: error.message }, 500);
  }

  return c.json(nation);
});

// get nation from id
app.get('/api/nations/:id', async (c) => {
  const supabase = c.get('supabase');
  const { data, error } = await supabase
    .from('nations')
    .select('*')
    .eq('id', c.req.param('id'))
    .single();

  if (error) {
    console.error('error: ', error.message);
    return c.json(
      { error: error.message },
      error.code === 'PGRST116' ? 404 : 500
    );
  }

  return c.json(data);
});

// create a new nation
app.post('/api/nations', async (c) => {
  const supabase = c.get('supabase');
  const session = c.get('session');
  const body = await c.req.json().catch(() => null);

  if (!body || !body.name)
    return c.json({ error: 'no name' }, 400);

  const { data, error } = await supabase
    .from('nations')
    .insert({ name: body.name, user_id: session.user.id })
    .select('*')
    .single();

  if (error) {
    console.error('error: ', error.message);
    return c.json({ error: error.message }, 500);
  }

  return c.json(data, 201);
});

// update asynchronous data state
app.patch('/api/nations/:id', async (c) => {
  const supabase = c.get('supabase');
  const body = await c.req.json().catch(() => null);

  if (!body)
    return c.json({ error: 'invalid request body' }, 400);

  const allowed = {};
  if (typeof body.name === 'string')
    allowed.name = body.name;
  if (typeof body.is_paused === 'boolean')
    allowed.is_paused = body.is_paused;

  if (Object.keys(allowed).length === 0)
    return c.json({ error: 'invalid field' }, 400);

  const { data, error } = await supabase
    .from('nations')
    .update(allowed)
    .eq('id', c.req.param('id'))
    .select('*')
    .single();

  if (error) {
    console.error('error: ', error.message);
    return c.json({ error: error.message }, 500);
  }

  return c.json(data);
});

// remove nation
app.delete('/api/nations/:id', async (c) => {
  const supabase = c.get('supabase');
  const { error } = await supabase
    .from('nations')
    .delete()
    .eq('id', c.req.param('id'));

  if (error) {
    console.error('error: ', error.message);
    return c.json({ error: error.message }, 500);
  }

  return c.body(null, 204);
});

/* --// action queue //--
   ; actions are submitted by nation owners and queued for the weekly tick
   ; users can list, submit, and cancel their own pending actions
   ; the tick (or admin override) transitions status to applied/rejected
*/

// get current actions for a nation
app.get('/api/nations/:id/actions', async (c) => {
  const supabase = c.get('supabase');
  const { data, error } = await supabase
    .from('actions')
    .select('*')
    .eq('nation_id', c.req.param('id'))
    .order('submitted_at', { ascending: false });

  if (error) {
    console.error('error: ', error.message);
    return c.json({ error: error.message }, 500);
  }

  return c.json(data);
});

// post action to the queue
app.post('/api/nations/:id/actions', async (c) => {
  return c.json({
    error: 'Direct structure actions are disabled. Purchase the item and submit placement from map inventory.',
    code: 'SHOP_INVENTORY_REQUIRED',
  }, 410);
});

// cancel a pending action
app.delete('/api/nations/:id/actions/:actionId', async (c) => {
  const supabase = c.get('supabase');

  const { data: action, error: fetchError } = await supabase
    .from('actions')
    .select('status')
    .eq('id', c.req.param('actionId'))
    .maybeSingle();

  if (fetchError) {
    console.error('error: ', fetchError.message);
    return c.json({ error: fetchError.message }, 500);
  }

  if (!action)
    return c.json({ error: 'action not found' }, 404);

  if (action.status !== 'pending')
    return c.json({ error: 'only pending actions can be cancelled' }, 400);
  // get action
  const { error } = await supabase
    .from('actions')
    .delete()
    .eq('id', c.req.param('actionId'));

  if (error) {
    console.error('error: ', error.message);
    return c.json({ error: error.message }, 500);
  }

  return c.body(null, 204);
});

/* --// unit shop //--
   ; allows purchasing of tiles and units for gold or elixir
   ; writes to nation row data, holds variables for tick conditionals
   
*/

app.get('/api/shop', async (c) => {
  const supabase = c.get('supabase');
  const session = c.get('session');

  const { data: items, error: itemError } = await supabase
    .from('shop_items')
    .select('code,name,category,gold_cost,elixir_cost,footprint_hexes,weekly_gold_income,weekly_elixir_income,max_per_week,active,placement_type,roleplay_only')
    .eq('active', true)
    .order('category')
    .order('code');

  if (itemError)
    return c.json({ error: itemError.message }, 500);

  const { data: offsets, error: offsetError } = await supabase
    .from('shop_hex_offsets')
    .select('item_code,anchor_parity,dq,dr');

  if (offsetError)
    return c.json({ error: offsetError.message }, 500);

  const offsetsByItem = (offsets || []).reduce((groups, offset) => {
    groups[offset.item_code] = groups[offset.item_code] || [];
    groups[offset.item_code].push({ anchor_parity: offset.anchor_parity, dq: offset.dq, dr: offset.dr });
    return groups;
  }, {});

  const { data: nations, error: nationError } = await supabase
    .from('nations')
    .select('id')
    .eq('user_id', session.user.id);

  if (nationError)
    return c.json({ error: nationError.message }, 500);

  const nation = nations?.[0] || null;
  let inventory = [];
  let pendingPlacements = [];
  let territoryAnchors = [];
  if (nation) {
    const { data, error } = await supabase
      .from('nation_inventory')
      .select('item_code,quantity')
      .eq('nation_id', nation.id);
    if (error)
      return c.json({ error: error.message }, 500);
    inventory = data || [];

    const { data: pendingActions, error: pendingError } = await supabase
      .from('actions')
      .select('payload')
      .eq('nation_id', nation.id)
      .eq('type', 'place_shop_item')
      .in('status', ['pending', 'accepted']);
    if (pendingError)
      return c.json({ error: pendingError.message }, 500);
    pendingPlacements = (pendingActions || []).map((action) => action.payload);

    const { data: territoryPurchases, error: territoryError } = await supabase
      .from('shop_purchase_log')
      .select('anchor_tile_id')
      .eq('nation_id', nation.id)
      .eq('item_code', 'territory_tile')
      .not('anchor_tile_id', 'is', null);
    if (territoryError)
      return c.json({ error: territoryError.message }, 500);
    territoryAnchors = territoryPurchases || [];
  }

  return c.json({
    items: (items || []).map((item) => ({ ...item, footprint: offsetsByItem[item.code] || [] })),
    inventory,
    pending_placements: pendingPlacements,
    territory_anchors: territoryAnchors,
    nation_id: nation?.id || null,
  });
});

app.post('/api/shop/purchase', async (c) => {
  const supabase = supabaseAdmin();
  const session = c.get('session');
  const body = await c.req.json().catch(() => null);
  if (!body || typeof body.item_code !== 'string' || !Number.isInteger(body.quantity) || body.quantity < 1)
    return c.json({ error: 'invalid purchase request' }, 400);

  const { data, error } = await supabase.rpc('purchase_shop_item', {
    p_nation_id: body.nation_id,
    p_item_code: body.item_code,
    p_quantity: body.quantity,
    p_tile_id: body.tile_id || null,
    p_user_id: session.user.id,
  });

  if (error) {
    const insufficient = /insufficient funds/i.test(error.message);
    return c.json({
      error: error.message,
      code: insufficient ? 'INSUFFICIENT_FUNDS' : error.code,
    }, insufficient ? 409 : 400);
  }

  return c.json(data, 201);
});

app.post('/api/shop/place', async (c) => {
  const supabase = supabaseAdmin();
  const session = c.get('session');
  const body = await c.req.json().catch(() => null);
  if (!body || typeof body.item_code !== 'string' || typeof body.tile_id !== 'string' || !Number.isInteger(body.nation_id))
    return c.json({ error: 'invalid placement request' }, 400);

  const territoryPurchase = body.item_code === 'territory_tile';
  const { data, error } = territoryPurchase
    ? await supabase.rpc('queue_territory_purchase', {
        p_nation_id: body.nation_id,
        p_tile_id: body.tile_id,
        p_user_id: session.user.id,
      })
    : await supabase.rpc('queue_shop_placement', {
        p_nation_id: body.nation_id,
        p_item_code: body.item_code,
        p_tile_id: body.tile_id,
        p_user_id: session.user.id,
      });

  if (error) {
    const message = error.message || 'Placement failed.';
    const code = /footprint tiles not owned/i.test(message)
      ? 'FOOTPRINT_NOT_OWNED'
      : /footprint tiles already occupied/i.test(message)
        ? 'FOOTPRINT_OCCUPIED'
        : /inventory/i.test(message)
          ? 'ITEM_NOT_IN_INVENTORY'
          : error.code;
    const status = error.code === '42501' ? 403 : 409;
    return c.json({ error: message, code }, status);
  }

  return c.json(data, 202);
});

app.get('/api/map', async (c) => {
  const supabase = supabaseAdmin();
  const session = c.get('session');
  const [
    { data: tiles, error: tileError },
    { data: nations, error: nationError },
    { data: structures, error: structureError },
    { data: territoryPurchases, error: territoryError },
  ] =
    await Promise.all([
      supabase.from('map_tiles').select('id, q, r, nation_id').order('r').order('q'),
      supabase.from('nations').select('id, name, is_paused, user_id, gold, elixir'),
      supabase.from('nation_structures').select('*'),
      supabase.from('shop_purchase_log').select('nation_id,anchor_tile_id').eq('item_code', 'territory_tile').not('anchor_tile_id', 'is', null),
    ]);

  if (tileError || nationError || structureError || territoryError) {
    console.error('world map query failed:', tileError?.message || nationError?.message || structureError?.message || territoryError?.message);
    return c.json({ error: 'failed to load world map' }, 500);
  }

  const structuresByNation = (structures || []).reduce((groups, structure) => {
    groups[structure.nation_id] = groups[structure.nation_id] || [];
    groups[structure.nation_id].push(structure);
    return groups;
  }, {});

  return c.json({
    tiles: tiles || [],
    territory_anchors: territoryPurchases || [],
    nations: (nations || []).map((nation) => ({
      id: nation.id,
      name: nation.name,
      is_paused: nation.is_paused,
      is_mine: nation.user_id === session.user.id,
      gold: nation.gold ?? 0,
      elixir: nation.elixir ?? 0,
      structures: structuresByNation[nation.id] || [],
    })),
  });
});

app.get('/api/map/tiles', async (c) => {
  try {
    const { data: tiles, error } = await supabaseAdmin()
      .from('map_tiles')
      .select('id, q, r, nation_id')
      .order('r')
      .order('q');

    if (error) throw error;

    return c.json(tiles || []);
  } catch (err) {
    console.error('failed to retrieve global tiles: ', err);
    return c.json({ error: 'Internal Server Error' }, 500);
  }
});

app.delete('/api/map/tiles/:tileId/structure', requireAdmin, async (c) => {
  const tileId = c.req.param('tileId');
  const supabase = supabaseAdmin();

  const { error } = await supabase
    .from('nation_structures')
    .delete()
    .eq('tile_id', tileId);

  if (error) return c.json({ error: error.message }, 500);
  return c.json({ success: true });
});

// error catcher for unlogged errors
app.onError((err, c) => {
  console.error('logged error: ', err.message);
  return c.text('potentially unknown error', 500);
});

/* --// weekly tick //--
   ; processes all pending actions, applies resource income, and
   ; transitions action statuses to applied or rejected
   ; protected by auth so only logged-in users can trigger it manually
*/

app.post('/api/tick', requireAdmin, async (c) => {
  const admin = supabaseAdmin();

  const { data, error } = await admin.rpc('process_world_tick');

  if (error) {
    console.error('Tick execution failed:', error.message);
    return c.json({ error: 'Failed to process world tick' }, 500);
  }

  return c.json({
    success: true,
    result: data,
  });
});

/* --// admin-role routing //--
   ; requires admin priviledges through specific db paradigm that bypasses RLS 
   ; ids stored as text so that better auth can consume them
   ; submitting actions creates an audit record in a dedicated db-side table
   ; filtered queries for action get, nations get, to avoid fixed param. endpoints
*/

// get all nations (admin authority)
app.get('/api/admin/nations', async (c) => {
  const { data, error } = await supabaseAdmin()
    .from('nations')
    .select('*')
    .order('id', { ascending: true });

  if (error) {
    console.error('error on admin nations query: ', error.message);
    return c.json({ error: 'failed to load nations' }, 500);
  }

  return c.json({ data: data || [] });
});

// get all nation actions
app.get('/api/admin/actions', async (c) => {
  const q = c.req.query();
  const status = q.status;
  const nationId = q.nation_id;

  const limit = Math.min(Number(q.limit) || 50, 100);
  const offset = Math.max(Number(q.offset) || 0, 0);

  const validStatuses = [
    "pending",
    "accepted",
    "rejected",
    "applied"
  ];

  if (status && !validStatuses.includes(status))
    return c.json({ error: 'unknown status' }, 400);

  // build a request on data the api verified
  let request = supabaseAdmin()
    .from('actions')
    .select('*', { count: 'exact' })
    .order('submitted_at', { ascending: false })
    .range(offset, offset + limit - 1);

  if (status)
    request = request.eq('status', status);

  if (nationId) {
    const thisNationId = Number(nationId);

    if (!Number.isInteger(thisNationId))
      return c.json({ error: 'non-integer nation_id' }, 400);

    request = request.eq('nation_id', thisNationId);
  }

  // now pass to supabase on await
  const { data, error, count } = await request;

  if (error) {
    console.error('error on admin actions query: ', error.message);
    return c.json({ error: 'failed to load actions' }, 500); // DNE
  }

  return c.json({
    data: data || [],
    pagination: {
      limit, offset, total: count || 0,
    },
  });
});

// admin review for actions: pending -> accepted/rejected
// `applied` is a part of the union, but handled by db
app.patch('/api/admin/actions/:id', async (c) => {
  const actionId = c.req.param('id');
  const body = await c.req.json().catch(() => null);
  const session = c.get('session');

  if (!body || !['accepted', 'rejected'].includes(body.status))
    return c.json({ error: 'status must be accepted or rejected' }, 400);

  if (typeof body.reason !== 'string' || !body.reason.trim())
    return c.json({ error: 'reason is required' }, 400);

  const { error } = await supabaseAdmin().rpc('review_action', {
    action_id: actionId,
    admin_user_id: session.user.id,
    new_status: body.status,
    reason: body.reason.trim(),
  });

  if (error) {
    console.error('action review failed: ', error.message);

    switch (error.code) {
      // custom error codes dispatched from action audit function
      case '22023':
        return c.json({ error: error.message }, 400);
      case 'P0002':
        return c.json({ error: error.message }, 404);
      case '55000':
        return c.json({ error: error.message }, 409);
      case '42501':
        return c.json({ error: error.message }, 403);
      default:
        return c.json({ error: 'failed to review action' }, 500);
    }
  }

  return c.json({ ok: true });
});

function adminRpcError(c, error) {
  switch (error.code) {
    case '22023': return c.json({ error: error.message }, 400);
    case 'P0002': return c.json({ error: error.message }, 404);
    case '55000': return c.json({ error: error.message }, 409);
    case '42501': return c.json({ error: error.message }, 403);
    default: return c.json({ error: 'administrative mutation failed' }, 500);
  }
}

app.get('/api/admin/diplomacy/wars', async (c) => {
  const status = c.req.query('status');
  let query = supabaseAdmin()
    .from('wars')
    .select('*, init_nation:init_nation_id(id, name), targ_nation:targ_nation_id(id, name)')
    .order('created_at', { ascending: false });
  if (status) query = query.eq('status', status);
  const { data, error } = await query;
  if (error) return c.json({ error: 'failed to load admin wars' }, 500);
  return c.json({ data: data || [] });
});

app.get('/api/admin/diplomacy/battles', async (c) => {
  const status = c.req.query('status');
  let query = supabaseAdmin()
    .from('battles')
    .select('*, attacker:attacker_nation_id(id, name), defender:defender_nation_id(id, name), war:war_id(id, status, init_nation:init_nation_id(id, name), targ_nation:targ_nation_id(id, name))')
    .order('created_at', { ascending: false });
  if (status) query = query.eq('status', status);
  const { data, error } = await query;
  if (error) return c.json({ error: 'failed to load admin battles' }, 500);
  return c.json({ data: data || [] });
});

app.get('/api/admin/diplomacy/audit', async (c) => {
  const entityType = c.req.query('entity_type');
  const entityId = c.req.query('entity_id');
  let query = supabaseAdmin()
    .from('diplomacy_audit')
    .select('*')
    .order('created_at', { ascending: false })
    .limit(200);
  if (entityType) query = query.eq('entity_type', entityType);
  if (entityId) query = query.eq('entity_id', entityId);
  const { data, error } = await query;
  if (error) return c.json({ error: 'failed to load diplomacy audit' }, 500);
  return c.json({ data: data || [] });
});

app.patch('/api/admin/diplomacy/wars/:id', async (c) => {
  const body = await c.req.json().catch(() => null);
  const session = c.get('session');
  if (!body || typeof body.status !== 'string' || typeof body.reason !== 'string')
    return c.json({ error: 'status and reason are required' }, 400);
  const { error } = await supabaseAdmin().rpc('admin_review_war', {
    review_war_id: c.req.param('id'),
    reviewer_id: session.user.id,
    next_status: body.status,
    review_reason: body.reason.trim(),
  });
  if (error) return adminRpcError(c, error);
  return c.json({ ok: true });
});

app.patch('/api/admin/diplomacy/battles/:id', async (c) => {
  const body = await c.req.json().catch(() => null);
  const session = c.get('session');
  if (!body || typeof body.status !== 'string' || typeof body.reason !== 'string')
    return c.json({ error: 'status and reason are required' }, 400);
  const { error } = await supabaseAdmin().rpc('admin_review_battle', {
    review_battle_id: c.req.param('id'),
    reviewer_id: session.user.id,
    next_status: body.status,
    review_reason: body.reason.trim(),
    destroyed_buildings: Number.isInteger(body.buildings_destroyed) ? body.buildings_destroyed : 0,
    destroyed_percent: Number(body.destroyed_percentage) || 0,
  });
  if (error) return adminRpcError(c, error);
  return c.json({ ok: true });
});

/* --// nation diplomacy routing //--
    ; normal requests from authenticated users
    ; CRUD actions check against nation user id and user id always
    ; used for the diplomacy dashboard--wars, incoming declarations, battle states
*/

// gets nations
app.get('/api/diplomacy/nations', async (c) => {
  const supabase = supabaseAdmin();
  const session = c.get('session');

  const { data: userNation } = await supabase
    .from('nations')
    .select('id')
    .eq('user_id', session.user.id)
    .single();

  const userNationId = userNation ? userNation.id : null;

  let query = supabase.from('nations').select('id, name, created_at').order('created_at', { ascending: false });

  if (userNationId) {
    query = query.neq('id', userNationId);
  }

  const { data, error } = await query;

  if (error) {
    console.error('error: ', error.message);
    return c.json({ error: error.message }, 500);
  }

  return c.json({ nations: data || [] });
});

// get nation in wars
app.get('/api/diplomacy/wars', async (c) => {
  const supabase = supabaseAdmin();
  const session = c.get('session');

  const { data: nation, error: nationError } = await supabase
    .from('nations')
    .select('id')
    .eq('user_id', session.user.id)
    .single();

  if (nationError || !nation?.id)
    return c.json({ error: 'You must control a nation to view wars.' }, 400);

  const { data, error } = await supabase
    .from('wars')
    .select('*, init_nation:init_nation_id(id, name), targ_nation:targ_nation_id(id, name)')
    .or(`init_nation_id.eq.${nation.id},targ_nation_id.eq.${nation.id}`);

  if (error) {
    console.error('Error fetching wars:', error.message);
    return c.json({ error: error.message }, 500);
  }

  return c.json({ wars: data || [], userNationId: nation.id });
});

// accept or reject diplomacy actions
app.patch('/api/diplomacy/wars/:id', authMiddleware, async (c) => {
  const supabase = c.get('supabase');
  const session = c.get('session');
  const warId = c.req.param('id');
  const { status } = await c.req.json();

  if (!['active', 'rejected'].includes(status)) {
    return c.json({ error: 'Invalid status update.' }, 400);
  }

  const { data: nation, error: nationError } = await supabase
    .from('nations')
    .select('id')
    .eq('user_id', session.user.id)
    .single();

  if (nationError || !nation) {
    return c.json({ error: 'Nation not found.' }, 400);
  }

  const { data: war, error: warError } = await supabase
    .from('wars')
    .select('*')
    .eq('id', warId)
    .single();

  if (warError || !war) {
    return c.json({ error: 'War proposal not found.' }, 400);
  }

  if (war.targ_nation_id !== nation.id) {
    return c.json({ error: 'Unauthorized to modify this war.' }, 403);
  }

  if (war.status !== 'pending')
    return c.json({ error: 'Only pending war proposals can be reviewed.' }, 409);

  const { data, error } = await supabase
    .from('wars')
    .update({ status })
    .eq('id', warId)
    .select()
    .single();

  if (error) {
    console.error('Error updating war status:', error.message);
    return c.json({ error: error.message }, 500);
  }

  return c.json({ success: true, war: data });
});

// create diplomacy actions
app.post('/api/diplomacy/wars', async (c) => {
  const supabase = c.get('supabase');
  const session = c.get('session');
  const body = await c.req.json().catch(() => null);
  const targetNationId = body?.targetNationId;

  if (!targetNationId)
    return c.json({ error: 'Target nation ID is required.' }, 400);

  const { data: nation, error: nationError } = await supabase
    .from('nations')
    .select('id')
    .eq('user_id', session.user.id)
    .single();

  if (nationError || !nation)
    return c.json({ error: 'You must control a nation to declare war.' }, 400);

  const initNationId = nation.id;
  const targetIdNum = Number(targetNationId);

  if (!Number.isInteger(targetIdNum))
    return c.json({ error: 'Target nation ID must be an integer.' }, 400);

  const { data: targetNation, error: targetError } = await supabase
    .from('public_nations')
    .select('id')
    .eq('id', targetIdNum)
    .maybeSingle();

  if (targetError) return c.json({ error: 'failed to validate target nation' }, 500);
  if (!targetNation) return c.json({ error: 'Target nation not found.' }, 404);

  if (initNationId === targetIdNum)
    return c.json({ error: 'You cannot declare war on your own nation.' }, 400);

  const { data, error } = await supabase
    .from('wars')
    .insert({ init_nation_id: initNationId, targ_nation_id: targetIdNum, status: 'pending' })
    .select()
    .single();

  if (error) {
    if (error.code === '23505')
      return c.json({ error: 'A pending or active war already exists with this nation.' }, 409);
    console.error('Error creating war:', error.message);
    return c.json({ error: error.message }, 500);
  }

  return c.json({ success: true, war: data }, 201);
});

// -- battles --

app.get('/api/diplomacy/wars/:warId/battles', async (c) => {
  const supabase = c.get('supabase');
  const warId = c.req.param('warId');

  const { data: battles, error } = await supabase
    .from('battles')
    .select('*, attacker:attacker_nation_id(id, name), defender:defender_nation_id(id, name)')
    .eq('war_id', warId)
    .order('created_at', { ascending: false });

  if (error) {
    console.error('battle query failed:', error.message);
    return c.json({ error: 'failed to load battles' }, 500);
  }

  const records = battles || [];
  return c.json({
    battles: records,
    summary: {
      battles: records.length,
      buildingsDestroyed: records.reduce((total, battle) => total + battle.buildings_destroyed, 0),
      destroyedPercentage: records.length
        ? records.reduce((total, battle) => total + Number(battle.destroyed_percentage), 0) / records.length
        : 0,
    },
  });
});

app.post('/api/diplomacy/wars/:warId/battles', async (c) => {
  const supabase = c.get('supabase');
  const session = c.get('session');
  const warId = c.req.param('warId');

  const { data: war, error: warError } = await supabase
    .from('wars')
    .select('*')
    .eq('id', warId)
    .single();

  if (warError || !war || war.status !== 'active') {
    return c.json({ error: 'Invalid or inactive war conflict.' }, 400);
  }

  const { data: nation, error: nationError } = await supabase
    .from('nations')
    .select('id')
    .eq('user_id', session.user.id)
    .single();

  if (nationError || !nation)
    return c.json({ error: 'Nation not found.' }, 400);

  if (nation.id !== war.init_nation_id && nation.id !== war.targ_nation_id)
    return c.json({ error: 'You are not a belligerent in this war.' }, 403);

  const attackerNationId = nation.id;
  const defenderNationId = nation.id === war.init_nation_id
    ? war.targ_nation_id
    : war.init_nation_id;

  const { data: structures, error: structureError } = await supabase
    .from('nation_structures')
    .select('quantity')
    .eq('nation_id', defenderNationId);

  if (structureError)
    return c.json({ error: 'failed to capture defender state' }, 500);

  const buildingsAtStart = (structures || []).reduce((total, structure) => total + structure.quantity, 0);

  const { data, error } = await supabase
    .from('battles')
    .insert({
      war_id: war.id,
      attacker_nation_id: attackerNationId,
      defender_nation_id: defenderNationId,
      buildings_at_start: buildingsAtStart,
      status: 'pending',
    })
    .select()
    .single();

  if (error) {
    console.error('battle creation failed:', error.message);
    return c.json({ error: 'failed to create battle' }, 500);
  }

  return c.json({ success: true, battle: data }, 201);
});

/* --// admin map paint tentative //--
    ; receives front-end brush coordinates, translates them to a change in backend
*/

app.post('/api/admin/map/paint', async (c) => {
  const body = await c.req.json().catch(() => null);
  if (!body || !Array.isArray(body.tiles))
    return c.json({ error: 'Invalid payload. Expected an array of tiles.' }, 400);

  if (body.tiles.length < 1 || body.tiles.length > 5000)
    return c.json({ error: 'Tile batch must contain between 1 and 5000 coordinates.' }, 400);

  const coordinates = new Set();
  for (const tile of body.tiles) {
    if (!Number.isInteger(tile?.q) || !Number.isInteger(tile?.r) || tile.q < -35000 || tile.q > 35000 || tile.r < -35000 || tile.r > 35000)
      return c.json({ error: 'Tile q/r coordinates must be integers between -35000 and 35000.' }, 400);
    coordinates.add(`${tile.q},${tile.r}`);
  }

  const rows = [...coordinates].map((coordinate) => {
    const [q, r] = coordinate.split(',').map(Number);
    return { q, r };
  });

  const supabase = supabaseAdmin();

  const { error } = await supabase
    .from('map_tiles')
    .upsert(rows, { onConflict: 'q,r', ignoreDuplicates: true });

  if (error) {
    console.error('Batch map creation error:', error.message);
    return c.json({ error: 'Failed to create map tiles' }, 500);
  }

  return c.json({ success: true, count: rows.length });
});

export default app;