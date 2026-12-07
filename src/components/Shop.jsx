import { useEffect, useState } from 'react';
import { getShopFootprint } from '../lib/shop-footprint.js';

function footprintLayout(item) {
  const cells = getShopFootprint(item);
  const points = cells.map(({ dq, dr }) => ({
    dq,
    dr,
    left: dq * 24 + (((((1 + dr) % 2) + 2) % 2) - 1) * 12,
    top: dr * 21,
  }));
  const minLeft = Math.min(...points.map((point) => point.left));
  const minTop = Math.min(...points.map((point) => point.top));
  const maxLeft = Math.max(...points.map((point) => point.left));
  const maxTop = Math.max(...points.map((point) => point.top));

  return {
    width: maxLeft - minLeft + 28,
    height: maxTop - minTop + 32,
    cells: points.map((point) => ({
      key: `${point.dq},${point.dr}`,
      left: point.left - minLeft,
      top: point.top - minTop,
    })),
  };
}

export default function Shop({ onBack, onOpenMap }) {
  const [shop, setShop] = useState({ items: [], inventory: [], nation_id: null });
  const [nation, setNation] = useState(null);
  const [loading, setLoading] = useState(true);
  const [busyItem, setBusyItem] = useState('');
  const [error, setError] = useState('');
  const [notice, setNotice] = useState('');
  const [pendingPurchase, setPendingPurchase] = useState(null);

  async function loadShop() {
    setLoading(true);
    setError('');
    try {
      const [shopResponse, nationResponse] = await Promise.all([
        fetch('/api/shop', { credentials: 'include' }),
        fetch('/api/nations', { credentials: 'include' }),
      ]);
      const [shopBody, nationBody] = await Promise.all([
        shopResponse.json().catch(() => null),
        nationResponse.json().catch(() => null),
      ]);
      if (!shopResponse.ok) throw new Error(shopBody?.error || 'Failed to load shop');
      if (!nationResponse.ok) throw new Error(nationBody?.error || 'Failed to load nations');

      setShop(shopBody);
      setNation(nationBody?.find((item) => item.id === shopBody.nation_id) || nationBody?.[0] || null);
    } catch (requestError) {
      setError(requestError.message);
    } finally {
      setLoading(false);
    }
  }

  useEffect(() => { loadShop(); }, []);

  function canAfford(item) {
    return (nation?.gold ?? 0) >= item.gold_cost && (nation?.elixir ?? 0) >= item.elixir_cost;
  }

  function requestPurchase(item) {
    setError('');
    setNotice('');

    if (!shop.nation_id) {
      setError('Create a nation before using the shop.');
      return;
    }

    if (!canAfford(item)) {
      setError(`Insufficient funds for ${item.name}. Required: ${item.gold_cost.toLocaleString()} gold and ${item.elixir_cost.toLocaleString()} elixir. Available: ${(nation?.gold ?? 0).toLocaleString()} gold and ${(nation?.elixir ?? 0).toLocaleString()} elixir.`);
      return;
    }

    setPendingPurchase(item);
  }

  async function purchase(item) {
    if (!shop.nation_id) {
      setError('Create a nation before using the shop.');
      return;
    }

    setBusyItem(item.code);
    setError('');
    setNotice('');
    try {
      const response = await fetch('/api/shop/purchase', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        credentials: 'include',
        body: JSON.stringify({
          nation_id: shop.nation_id,
          item_code: item.code,
          quantity: 1,
          tile_id: null,
        }),
      });
      const body = await response.json().catch(() => null);
      if (!response.ok) throw new Error(body?.error || 'Purchase failed');

      setNotice(`${item.name} purchased.`);
      setPendingPurchase(null);
      await loadShop();
    } catch (requestError) {
      setError(requestError.message);
    } finally {
      setBusyItem('');
    }
  }

  function inventoryFor(itemCode) {
    return shop.inventory.find((entry) => entry.item_code === itemCode)?.quantity || 0;
  }

  function pendingFor(itemCode) {
    return shop.pending_placements?.filter((placement) => placement.item_code === itemCode).length || 0;
  }

  if (loading) {
    return (
      <div className="dashboard">
        <header className="dashboard-header">
          <button className="back-button" onClick={onBack}>← Back</button>
          <div className="header-right"><strong>Shop</strong></div>
        </header>
        <main className="dashboard-main"><p className="muted">Loading shop...</p></main>
      </div>
    );
  }

  return (
    <div className="dashboard">
      <header className="dashboard-header">
        <button className="back-button" onClick={onBack}>← Back</button>
        <div className="header-right">
          {nation && (
            <span className="shop-balance">
              <strong>{nation.gold ?? 0}</strong> gold · <strong>{nation.elixir ?? 0}</strong> elixir
            </span>
          )}
          <button type="button" className="admin-button" onClick={onOpenMap}>Open Map</button>
        </div>
      </header>

      <main className="dashboard-main shop-page">
        <div className="section-header">
          <div>
            <h2>Nation Shop</h2>
            <p className="muted">Purchase items, then place structures in the World Map.</p>
          </div>
          <button type="button" className="refresh-button" onClick={loadShop} disabled={loading}>Refresh</button>
        </div>

        {error && <p className="auth-error">{error}</p>}
        {notice && <p className="shop-notice">{notice}</p>}

        <div className="shop-catalog">
          {shop.items.map((item) => {
            const inventory = inventoryFor(item.code);
            const isTerritory = item.category === 'territory';
            const footprint = footprintLayout(item);
            const price = [
              item.gold_cost > 0 ? `${item.gold_cost.toLocaleString()} gold` : '',
              item.elixir_cost > 0 ? `${item.elixir_cost.toLocaleString()} elixir` : '',
            ].filter(Boolean).join(' + ') || 'Free';

            return (
              <article className="shop-card" key={item.code}>
                <div className="shop-card-heading">
                  <span className="shop-category">{item.category}</span>
                  <h3>{item.name}</h3>
                  {item.roleplay_only && (
                    <span className="shop-roleplay-note">
                      {item.code === 'military_unit' ? 'Roleplay item · mechanics unspecified' : 'Roleplay item'}
                    </span>
                  )}
                </div>

                <div className="shop-card-specs">
                  <div><span>Price</span><strong>{price}</strong></div>
                  <div><span>Footprint</span><strong>{footprint.cells.length} hex{footprint.cells.length === 1 ? '' : 'es'}</strong></div>
                  {item.weekly_gold_income > 0 && (
                    <div><span>Income</span><strong>+{item.weekly_gold_income.toLocaleString()} gold/week</strong></div>
                  )}
                  {item.max_per_week && (
                    <div><span>Limit</span><strong>{item.max_per_week} / week</strong></div>
                  )}
                </div>

                <div className="shop-footprint-row">
                  <span>Map footprint</span>
                  <div
                    className={`shop-footprint-preview ${isTerritory ? 'territory' : 'structure'}`}
                    style={{ width: footprint.width, height: footprint.height }}
                    aria-label={`${footprint.cells.length} hex footprint`}
                  >
                    {footprint.cells.map((cell) => (
                      <span key={cell.key} style={{ left: cell.left, top: cell.top }} />
                    ))}
                  </div>
                  <strong>{footprint.cells.length} hex{footprint.cells.length === 1 ? '' : 'es'}</strong>
                </div>

                <div className="shop-card-actions">
                  {!isTerritory && (
                    <span className="shop-inventory">
                      {Math.max(0, inventory - pendingFor(item.code))} available
                      {pendingFor(item.code) > 0 ? ` · ${pendingFor(item.code)} pending` : ''}
                    </span>
                  )}
                  <button
                    type="button"
                    className="auth-button"
                    disabled={!isTerritory && (busyItem === item.code || !shop.nation_id)}
                    onClick={() => isTerritory ? requestPurchase(item) : requestPurchase(item)}
                  >
                    {isTerritory ? 'Choose Tile on Map' : busyItem === item.code ? 'Purchasing...' : 'Buy Item'}
                  </button>
                </div>
              </article>
            );
          })}
        </div>

        {shop.items.length === 0 && <p className="muted">No shop items are currently available.</p>}
      </main>

      {pendingPurchase && (
        <div className="modal-overlay" onClick={() => setPendingPurchase(null)}>
          <div className="modal-card" onClick={(event) => event.stopPropagation()}>
            <h3>Confirm purchase</h3>
            <p>
              Purchase {pendingPurchase.name} for {pendingPurchase.gold_cost.toLocaleString()} gold
              {pendingPurchase.elixir_cost > 0 ? ` and ${pendingPurchase.elixir_cost.toLocaleString()} elixir` : ''}?
            </p>
            {pendingPurchase.category === 'territory' && (
              <p className="muted">After confirmation, choose an anchor tile on the map. Territory is claimed after admin approval on the next tick.</p>
            )}
            <div className="modal-actions">
              <button type="button" className="cancel-button" onClick={() => setPendingPurchase(null)}>Cancel</button>
              <button
                type="button"
                className="auth-button"
                disabled={busyItem === pendingPurchase.code}
                onClick={() => {
                  if (pendingPurchase.category === 'territory') {
                    setPendingPurchase(null);
                    onOpenMap(pendingPurchase.code);
                  } else {
                    purchase(pendingPurchase);
                  }
                }}
              >
                Confirm
              </button>
            </div>
          </div>
        </div>
      )}
    </div>
  );
}
