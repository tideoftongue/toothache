import { useState, useEffect, useCallback } from 'react';

const ACTION_TYPES = [
  { type: 'build_gold_mine', label: 'Build Gold Mine' },
  { type: 'build_elixir_pump', label: 'Build Elixir Pump' },
  { type: 'build_elixir_storage', label: 'Build Elixir Storage' },
  { type: 'build_m_base', label: 'Build Military Base' },
];

function formatTimestamp(iso) {
  if (!iso) return '—';
  const d = new Date(iso);
  return d.toLocaleString(undefined, {
    month: 'short',
    day: 'numeric',
    hour: 'numeric',
    minute: '2-digit',
  });
}

export default function NationDetail({ nationId, onBack }) {
  const [nation, setNation] = useState(null);
  const [actions, setActions] = useState([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState('');
  const [refreshing, setRefreshing] = useState(false);
  const [ticking, setTicking] = useState(false);
  const [tickResult, setTickResult] = useState(null);

  const [mapRefreshKey, setMapRefreshKey] = useState(0);

  const fetchData = useCallback(async (isRefresh = false) => {
    if (isRefresh) setRefreshing(true);
    try {
      const [nationRes, actionsRes] = await Promise.all([
        fetch(`/api/nations/${nationId}`),
        fetch(`/api/nations/${nationId}/actions`),
      ]);

      if (!nationRes.ok) throw new Error('Failed to load nation');
      const nationData = await nationRes.json();
      setNation(nationData);

      if (actionsRes.ok) {
        const actionsData = await actionsRes.json();
        setActions(actionsData || []);
      }
    } catch (e) {
      setError(e.message);
    } finally {
      setLoading(false);
      setRefreshing(false);
    }
  }, [nationId]);

  useEffect(() => {
    fetchData();
  }, [fetchData]);

  async function handleTick() {
    setTicking(true);
    setTickResult(null);
    try {
      const res = await fetch('/api/tick', { method: 'POST' });
      const data = await res.json().catch(() => null);
      if (!res.ok)
        throw new Error(data?.error || 'Tick failed');

      setTickResult(data);
      setMapRefreshKey((value) => value + 1);
      await fetchData(true);
    } catch (e) {
      setTickResult({ error: e.message });
    } finally {
      setTicking(false);
    }
  }

  if (loading) {
    return (
      <div className="dashboard">
        <header className="dashboard-header">
          <button className="back-button" onClick={onBack}>
            ← Back
          </button>
        </header>
        <main className="dashboard-main">
          <p className="muted">Loading...</p>
        </main>
      </div>
    );
  }

  if (error) {
    return (
      <div className="dashboard">
        <header className="dashboard-header">
          <button className="back-button" onClick={onBack}>
            ← Back
          </button>
        </header>
        <main className="dashboard-main">
          <p className="auth-error">{error}</p>
        </main>
      </div>
    );
  }

  return (
    <div className="dashboard">
      <header className="dashboard-header">
        <button className="back-button" onClick={onBack}>
          ← Back
        </button>
        <div className="header-right">
          <button
            className="refresh-button"
            onClick={() => fetchData(true)}
            disabled={refreshing}
          >
            {refreshing ? 'Refreshing...' : '↻ Refresh'}
          </button>
        </div>
      </header>

      <main className="dashboard-main">
        <div className="detail-header">
          <h2>{nation.name}</h2>
          {nation.is_paused && <span className="badge">Paused</span>}
          <span className="last-updated">
            Last updated {formatTimestamp(nation.updated_at)}
          </span>
        </div>

        {tickResult && (
          <div className={`tick-result ${tickResult.error ? 'tick-error' : 'tick-success'}`}>
            {tickResult.error ? (
              <span>Tick failed: {tickResult.error}</span>
            ) : (
              <span>
                Tick complete - {tickResult.applied} applied, {tickResult.rejected} rejected, {tickResult.nationsUpdated} nations updated.
              </span>
            )}
          </div>
        )}

        <div className="resource-grid">
          <div className="resource-card">
            <span className="resource-label">Gold</span>
            <span className="resource-value">{nation.gold}</span>
            <span className="resource-sub">
              +{nation.gold_income}/tick · cap {nation.gold_max}
            </span>
          </div>
          <div className="resource-card">
            <span className="resource-label">Elixir</span>
            <span className="resource-value">{nation.elixir}</span>
            <span className="resource-sub">
              +{nation.elixir_income}/tick · cap {nation.elixir_max}
            </span>
          </div>
          <div className="resource-card">
            <span className="resource-label">Military Units</span>
            <span className="resource-value">{nation.m_units}</span>
            <span className="resource-sub">cap {nation.m_units_max}</span>
          </div>
        </div>

        <div className="buildings-grid">
          <div className="building-item">
            <span>Gold Mines</span>
            <strong>{nation.gold_mines}</strong>
          </div>
          <div className="building-item">
            <span>Elixir Pumps</span>
            <strong>{nation.elixir_pumps}</strong>
          </div>
          <div className="building-item">
            <span>Elixir Storage</span>
            <strong>{nation.elixir_storage}</strong>
          </div>
          <div className="building-item">
            <span>Gold Storage</span>
            <strong>{nation.gold_storage ?? 0}</strong>
          </div>
          <div className="building-item">
            <span>Military Bases</span>
            <strong>{nation.m_bases}</strong>
          </div>
        </div>

        <p className="muted">Use the World Map to place structures. Placements are submitted automatically for review.</p>
      </main>

    </div>
  );
}
