import { useEffect, useMemo, useRef, useState } from 'react';
import { getShopFootprint } from '../lib/shop-footprint.js';

const HEX_SIZE = 38;
const HEX_WIDTH = Math.sqrt(3) * HEX_SIZE;
const HEX_HEIGHT = 2 * HEX_SIZE;
const ROW_STEP = 1.5 * HEX_SIZE;

const UNIT_STYLES = {
  'build_gold_mine': { style: { backgroundColor: '#fef3c7', color: '#78350f', borderColor: '#ffb703' } },
  'build_gold_storage': { style: { backgroundColor: '#fef3c7', color: '#713f12', borderColor: '#d4a017' } },
  'build_elixir_pump': {
    style: { background: 'repeating-linear-gradient(45deg, #fde047, #fde047 6px, #eab308 6px, #eab308 12px)', color: '#000' }
  },
  'build_elixir_storage': { style: { backgroundColor: '#f3e8ff', color: '#581c87', borderColor: '#c084fc' } },
  'build_m_base': { style: { backgroundColor: '#ffe4e6', color: '#881337', borderColor: '#fb7185' } },
  'build_wall': { style: { backgroundColor: '#e5e7eb', color: '#374151', borderColor: '#6b7280' } },
  'build_citadel': { style: { backgroundColor: '#dbeafe', color: '#1e3a8a', borderColor: '#3b82f6' } },
  'build_iron_dome': { style: { backgroundColor: '#cffafe', color: '#164e63', borderColor: '#0891b2' } },
  'place_artillery': { style: { backgroundColor: '#fee2e2', color: '#7f1d1d', borderColor: '#dc2626' } },
  'place_military_unit': { style: { backgroundColor: '#dcfce7', color: '#14532d', borderColor: '#16a34a' } },
};
// yes, it's inline styling, but i got lazy

function position(tile) {
  const parity = ((tile.r % 2) + 2) % 2;
  return { left: tile.q * HEX_WIDTH + parity * (HEX_WIDTH / 2), top: tile.r * ROW_STEP };
}

export default function WorldMap({ onBack, initialShopMode = '' }) {
  const [world, setWorld] = useState({ tiles: [], nations: [] });
  const [nation, setNation] = useState(null);
  const [zoom, setZoom] = useState(1);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState('');
  const [notice, setNotice] = useState('');
  const [placing, setPlacing] = useState(false);
  const [shop, setShop] = useState({ items: [], inventory: [], pending_placements: [], territory_anchors: [], nation_id: null });
  const [shopMode, setShopMode] = useState(initialShopMode);
  const [pendingPlacement, setPendingPlacement] = useState(null);
  const [pan, setPan] = useState({ x: 0, y: 0 });
  const [isPanning, setIsPanning] = useState(false);
  const viewportRef = useRef(null);
  const pointerRef = useRef(null);
  const suppressClickRef = useRef(false);
  const hasCenteredRef = useRef(false);

  async function loadWorld() {
    setLoading(true);
    setError('');
    try {
      const response = await fetch('/api/map', {
        credentials: 'include'
      });

      const body = await response.json().catch(() => null);
      if (!response.ok) throw new Error(body?.error || 'Failed to load world map');

      setWorld(body);
      setNation(body.nations.find((item) => item.is_mine) || null);
    } catch (requestError) {
      setError(requestError.message);
    } finally {
      setLoading(false);
    }
  }

  async function loadShop() {
    try {
      const response = await fetch('/api/shop', { credentials: 'include' });
      const body = await response.json().catch(() => null);
      if (!response.ok) throw new Error(body?.error || 'Failed to load shop');
      setShop(body);
    } catch (requestError) {
      setNotice(requestError.message);
    }
  }

  useEffect(() => { loadWorld(); loadShop(); }, []);

  useEffect(() => {
    if (loading || hasCenteredRef.current || !world.tiles.length || !viewportRef.current) return;
    const bounds = world.tiles.reduce((current, tile) => {
      const point = position(tile);
      return {
        left: Math.min(current.left, point.left),
        right: Math.max(current.right, point.left + HEX_WIDTH),
        top: Math.min(current.top, point.top),
        bottom: Math.max(current.bottom, point.top + HEX_HEIGHT),
      };
    }, { left: Infinity, right: -Infinity, top: Infinity, bottom: -Infinity });
    const rect = viewportRef.current.getBoundingClientRect();
    setPan({
      x: rect.width / 2 - ((bounds.left + bounds.right) / 2) * zoom,
      y: rect.height / 2 - ((bounds.top + bounds.bottom) / 2) * zoom,
    });
    hasCenteredRef.current = true;
  }, [loading, world.tiles, zoom]);

  function handleViewportPointerDown(event) {
    if (event.button !== 1) return;
    event.preventDefault();
    event.currentTarget.setPointerCapture(event.pointerId);
    pointerRef.current = {
      id: event.pointerId,
      startX: event.clientX,
      startY: event.clientY,
      panX: pan.x,
      panY: pan.y,
      moved: false,
    };
  }

  function handleViewportPointerMove(event) {
    const pointer = pointerRef.current;
    if (!pointer || pointer.id !== event.pointerId) return;
    const dx = event.clientX - pointer.startX;
    const dy = event.clientY - pointer.startY;
    if (Math.hypot(dx, dy) > 4) {
      pointer.moved = true;
      setIsPanning(true);
      setPan({ x: pointer.panX + dx, y: pointer.panY + dy });
    }
  }

  function handleViewportPointerUp(event) {
    const pointer = pointerRef.current;
    if (!pointer || pointer.id !== event.pointerId) return;
    if (pointer.moved) {
      suppressClickRef.current = true;
      setTimeout(() => { suppressClickRef.current = false; }, 0);
    }
    pointerRef.current = null;
    setIsPanning(false);
  }

  useEffect(() => {
    const viewport = viewportRef.current;
    if (!viewport) return undefined;

    function handleWheel(event) {
      event.preventDefault();
      const rect = viewport.getBoundingClientRect();
      const cursorX = event.clientX - rect.left;
      const cursorY = event.clientY - rect.top;
      const worldX = (cursorX - pan.x) / zoom;
      const worldY = (cursorY - pan.y) / zoom;
      const nextZoom = Math.min(2.5, Math.max(0.35, zoom * Math.exp(-event.deltaY * 0.001)));
      setZoom(nextZoom);
      setPan({ x: cursorX - worldX * nextZoom, y: cursorY - worldY * nextZoom });
    }

    viewport.addEventListener('wheel', handleWheel, { passive: false });
    return () => viewport.removeEventListener('wheel', handleWheel);
  }, [pan, zoom]);

  const structures = useMemo(() => {
    return world.nations.flatMap((item) => item.structures.map((structure) => ({ ...structure, nationName: item.name })));
  }, [world.nations]);

  const footprintsByTile = useMemo(() => {
    const tilesByCoord = new Map(world.tiles.map((tile) => [`${tile.q},${tile.r}`, tile]));
    const tilesById = new Map(world.tiles.map((tile) => [tile.id, tile]));
    const result = {};

    function addFootprint(anchorId, itemCode, marker) {
      const anchor = tilesById.get(anchorId);
      const item = itemCode ? shop.items.find((entry) => entry.code === itemCode) : null;
      if (!anchor || (itemCode && !item)) return;

      const offsets = getShopFootprint(item, anchor.r);
      for (const offset of offsets) {
        const tile = tilesByCoord.get(`${anchor.q + offset.dq},${anchor.r + offset.dr}`);
        if (!tile) continue;
        if (marker.isTerritory && tile.nation_id !== marker.nation_id) continue;
        result[tile.id] = result[tile.id] || [];
        result[tile.id].push({ ...marker, isAnchor: tile.id === anchor.id });
      }
    }

    for (const structure of structures) {
      addFootprint(structure.tile_id, structure.shop_item_code, { ...structure, isTerritory: false });
    }

    for (const territory of world.territory_anchors || []) {
      addFootprint(territory.anchor_tile_id, 'territory_tile', {
        nation_id: territory.nation_id,
        isTerritory: true,
      });
    }

    return result;
  }, [shop.items, structures, world.tiles, world.territory_anchors]);

  async function handleTileClick(tile) {
    if (suppressClickRef.current) return;
    if (shopMode === 'territory_tile') {
      setPendingPlacement({ kind: 'territory_tile', tile });
      return;
    }
    if (shopMode) {
      setPendingPlacement({ kind: shopMode, tile });
      return;
    }
    const tileStructures = (footprintsByTile[tile.id] || []).filter((item) => !item.isTerritory);

    if (tileStructures.length === 0) {
      setNotice(`Tile ${tile.id}: drag a structure here.`);
      return;
    }

    const responseAdmin = await fetch('/api/admin/actions?status=pending');
    const bodyAdmin = await responseAdmin.json().catch(() => null);
    const isAdmin = bodyAdmin.response !== 403 && responseAdmin.ok;

    if (isAdmin) {
      const confirmed = window.confirm(`Admin Action: Clear all structures from Tile ${tile.id}?`);
      if (!confirmed) return;

      try {
        const deleteResponse = await fetch(`/api/map/tiles/${tile.id}/structure`, {
          method: 'DELETE',
          credentials: 'include',
        });

        if (!deleteResponse.ok) throw new Error('Failed to clear tile');

        setNotice(`Tile ${tile.id} cleared successfully.`);
        loadWorld();
      } catch (err) {
        setNotice(err.message);
      }
    } else {
      setNotice(`Tile ${tile.id} is occupied by ${tileStructures[0].nationName}.`);
    }
  }

  async function buyTerritoryTile(tileId) {
    if (!shop.nation_id) {
      setNotice('Create a nation before buying territory.');
      return;
    }
    setPlacing(true);
    setNotice('');
    try {
      const response = await fetch('/api/shop/place', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        credentials: 'include',
        body: JSON.stringify({
          nation_id: shop.nation_id,
          item_code: 'territory_tile',
          quantity: 1,
          tile_id: tileId,
        }),
      });
      const body = await response.json().catch(() => null);
      if (!response.ok) throw new Error(body?.error || 'Territory purchase failed');
      setNotice('Territory request submitted for admin review; it will be claimed on the next tick.');
      setShopMode('');
      await Promise.all([loadWorld(), loadShop()]);
    } catch (requestError) {
      setNotice(requestError.message);
    } finally {
      setPlacing(false);
    }
  }

  async function confirmPendingPlacement() {
    if (!pendingPlacement) return;
    if (pendingPlacement.kind === 'territory_tile') {
      await buyTerritoryTile(pendingPlacement.tile.id);
    } else {
      await placeShopItem(pendingPlacement.kind, pendingPlacement.tile.id);
    }
    setPendingPlacement(null);
  }

  async function placeShopItem(itemCode, tileId) {
    if (!shop.nation_id) {
      setNotice('Create a nation before placing items.');
      return;
    }
    setPlacing(true);
    setNotice('');
    try {
      const response = await fetch('/api/shop/place', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        credentials: 'include',
        body: JSON.stringify({ nation_id: shop.nation_id, item_code: itemCode, tile_id: tileId }),
      });
      const body = await response.json().catch(() => null);
      if (!response.ok) throw new Error(body?.error || 'Unable to request placement');
      setNotice('Placement request submitted for admin review. Inventory is consumed when approved.');
      setShopMode('');
      await Promise.all([loadWorld(), loadShop()]);
    } catch (requestError) {
      setNotice(requestError.message);
    } finally {
      setPlacing(false);
    }
  }

  if (loading) return <div className="dashboard"><main className="dashboard-main"><p className="muted">Loading world map...</p></main></div>;
  if (error) return <div className="dashboard"><main className="dashboard-main"><p className="auth-error">{error}</p></main></div>;

  return (
    <div className="dashboard map-page">
      <header className="dashboard-header">
        <button className="back-button" onClick={onBack}>← Dashboard</button>
        <div className="header-right"><strong>World Map</strong></div>
        
      </header>
      <main className="map-layout">
        <aside className="map-sidebar">
          <h2>Placement Inventory</h2>

          {nation && (
            <div className="resource-hud" style={{ marginBottom: '1rem', padding: '0.5rem', background: '#f8fafc', borderRadius: '4px' }}>
              <div>💰 Gold: <strong>{nation.gold ?? 0}</strong></div>
              <div>🧪 Elixir: <strong>{nation.elixir ?? 0}</strong></div>
            </div>
          )}

          <p className="muted">Select a purchased item, then choose its anchor tile. Placements require admin approval.</p>
          <div className="shop-panel">
            <h2>Inventory</h2>
            {shopMode === 'territory_tile' && (
              <p className="map-notice">Select an anchor for a 3-hex territory footprint. Unowned cells are added for 5,000 gold.</p>
            )}
            {shop.inventory.filter((entry) => entry.quantity > 0).map((entry) => {
              const item = shop.items.find((catalogItem) => catalogItem.code === entry.item_code);
              if (!item || !['structure', 'unit'].includes(item.category)) return null;
              const pendingCount = shop.pending_placements?.filter((placement) => placement.item_code === entry.item_code).length || 0;
              const availableCount = Math.max(0, entry.quantity - pendingCount);
              return (
                <button
                  type="button"
                  className={`structure-palette-item ${shopMode === entry.item_code ? 'selected' : ''}`}
                  disabled={placing || availableCount < 1}
                  key={entry.item_code}
                  onClick={() => setShopMode(shopMode === entry.item_code ? '' : entry.item_code)}
                >
                  <span>{item.name}{pendingCount > 0 ? ` · ${pendingCount} pending` : ''}</span><strong>{availableCount}</strong>
                </button>
              );
            })}
          </div>
          {notice && <p className="map-notice">{notice}</p>}
        </aside>
        <section className="world-map-panel">
          <div className="map-toolbar">
            <div><h1>Continents</h1><p className="muted">Left-click a tile for its action. Middle-drag pans; wheel zooms.</p></div>
            <div className="map-controls">
              <button type="button" onClick={() => setZoom((value) => Math.max(.35, value - .15))}>−</button>
              <span>{Math.round(zoom * 100)}%</span>
              <button type="button" onClick={() => setZoom((value) => Math.min(2.5, value + .15))}>+</button>
              <button onClick={loadWorld}>Refresh</button>
              <button onClick={() => { hasCenteredRef.current = false; loadWorld(); }}>Recenter</button>

            </div>
          </div>
          <div
            className={`world-map-viewport ${isPanning ? 'panning' : ''}`}
            ref={viewportRef}
            onPointerDown={handleViewportPointerDown}
            onPointerMove={handleViewportPointerMove}
            onPointerUp={handleViewportPointerUp}
            onPointerCancel={handleViewportPointerUp}
          >
            <div className="world-map-canvas" style={{ transform: `translate(${pan.x}px, ${pan.y}px) scale(${zoom})` }}>
              {world.tiles.map((tile) => {
                const footprintMarkers = footprintsByTile[tile.id] || [];
                const tileStructures = footprintMarkers.filter((item) => !item.isTerritory && item.isAnchor);
                const footprintStructures = footprintMarkers.filter((item) => !item.isTerritory);
                const hasTerritoryFootprint = footprintMarkers.some((item) => item.isTerritory);
                const pos = position(tile);
                const hasUnits = footprintStructures.length > 0;

                const primaryStructureType = hasUnits ? footprintStructures[0].structure_type : null;
                const styleConfig = primaryStructureType ? UNIT_STYLES[primaryStructureType] : null;

                return (
                  <div
                    className={`world-map-tile ${hasUnits ? 'occupied' : ''} ${hasTerritoryFootprint ? 'territory-footprint' : ''}`}
                    key={tile.id}
                    style={{
                      left: pos.left,
                      top: pos.top,
                      width: HEX_WIDTH,
                      height: HEX_HEIGHT,
                      ...(hasTerritoryFootprint ? { backgroundColor: 'rgba(20, 184, 166, .16)' } : {}),
                      ...(tile.nation_id ? { boxShadow: `inset 0 0 0 3px ${tile.nation_id === nation?.id ? '#16a34a' : '#64748b'}` } : {}),
                      ...(hasUnits ? styleConfig?.style : {})
                    }}
                    onClick={() => handleTileClick(tile)}
                    title={`Tile ${tile.q}, ${tile.r}`}
                  >
                    <span>{tile.q}, {tile.r}</span>
                    {tileStructures.map((item) => (
                      <strong key={`${item.id}-${item.structure_type}`}>
                        {shop.items.find((catalogItem) => catalogItem.code === item.shop_item_code)?.name || item.structure_type.replace('build_', '').replaceAll('_', ' ')} · {item.quantity}
                        <small>{item.nationName}</small>
                      </strong>
                    ))}
                  </div>
                );
              })}
            </div>
          </div>
        </section>
      </main>

      {pendingPlacement && (
        <div className="modal-overlay" onClick={() => setPendingPlacement(null)}>
          <div className="modal-card" onClick={(event) => event.stopPropagation()}>
            <h3>Confirm placement</h3>
            <p>
              {pendingPlacement.kind === 'territory_tile'
                ? `Request a 3-hex territory footprint anchored at ${pendingPlacement.tile.q}, ${pendingPlacement.tile.r} for 5,000 gold? It will be claimed after admin approval on the next tick.`
                : `Request placement of ${shop.items.find((item) => item.code === pendingPlacement.kind)?.name || pendingPlacement.kind} at tile ${pendingPlacement.tile.q}, ${pendingPlacement.tile.r}? Admin approval is followed by placement on the next tick.`}
            </p>
            <div className="modal-actions">
              <button type="button" className="cancel-button" onClick={() => setPendingPlacement(null)}>Cancel</button>
              <button type="button" className="auth-button" disabled={placing} onClick={confirmPendingPlacement}>
                {placing ? 'Confirming...' : 'Confirm'}
              </button>
            </div>
          </div>
        </div>
      )}
    </div>
  );
}
