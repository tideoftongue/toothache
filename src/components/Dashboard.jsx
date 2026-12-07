import { useState, useEffect } from 'react';
import { signOut } from '../lib/auth-client.js';

export default function Dashboard({ session, onSelectNation, onAdmin, onMap, onShop, onDiplomacy }) {
  const [nations, setNations] = useState([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState('');
  const [adminAccess, setAdminAccess] = useState(false);

  const [showCreate, setShowCreate] = useState(false);
  const [nationName, setNationName] = useState('');
  const [creating, setCreating] = useState(false);
  const [createError, setCreateError] = useState('');

  useEffect(() => {
    fetch('/api/nations', {
      credentials: 'include'
    })
      .then((r) => {
        if (!r.ok) throw new Error('Failed to load nations');
        return r.json();
      })
      .then((data) => {
        setNations(data || []);
        setLoading(false);
      })
      .catch((e) => {
        setError(e.message);
        setLoading(false);
      });
  }, []);

  useEffect(() => {
    let active = true;
    fetch('/api/admin/actions?status=pending&limit=1', { credentials: 'include' })
      .then((response) => {
        if (active) setAdminAccess(response.ok);
      })
      .catch(() => {
        if (active) setAdminAccess(false);
      });

    return () => { active = false; };
  }, []);

  async function handleSignOut() {
    await signOut();
    window.location.reload();
  }

  async function handleCreate(e) {
    e.preventDefault();
    if (!nationName.trim()) return;

    setCreating(true);
    setCreateError('');

    try {
      const res = await fetch('/api/nations', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ name: nationName.trim() }),
      });

      const data = await res.json().catch(() => null);

      if (!res.ok) {
        throw new Error(data?.error || 'Failed to create nation');
      }

      setNations((prev) => [...prev, data]);
      setNationName('');
      setShowCreate(false);
    } catch (e) {
      setCreateError(e.message);
    } finally {
      setCreating(false);
    }
  }

  function closeCreate() {
    if (creating) return;
    setShowCreate(false);
    setNationName('');
    setCreateError('');
  }

  return (
    <div className="dashboard">
      <header className="dashboard-header">
        <h1>Toothache</h1>
        <div className="header-right">
          <span className="user-email">{session?.user?.email}</span>
          <button onClick={onDiplomacy} className="admin-button">Diplomacy</button>
          <button onClick={onShop} className="admin-button">Shop</button>
          <button
            onClick={onAdmin}
            className="admin-button"
            disabled={!adminAccess}
            title={adminAccess ? 'Open admin tools' : 'Admin access required'}
          >
            Admin
          </button>
          <button onClick={onMap} className="admin-button">Map</button>
          <button onClick={handleSignOut} className="signout-button">
            Sign out
          </button>
        </div>
      </header>

      <main className="dashboard-main">
        <div className="section-header">
          <h2>Your Nations</h2>
          {!loading && !error && (
            <button
              className="create-button"
              onClick={() => setShowCreate(true)}
            >
              + New Nation
            </button>
          )}
        </div>

        {loading && <p className="muted">Loading…</p>}
        {error && <p className="auth-error">{error}</p>}

        {!loading && !error && nations.length === 0 && (
          <div className="empty-state">
            <p>You don't have any nations yet.</p>
            <p className="muted">Create one to start playing.</p>
          </div>
        )}

        {!loading && !error && nations.length > 0 && (
          <div className="nation-grid">
            {nations.map((n) => (
              <div
                key={n.id}
                className="nation-card"
                onClick={() => onSelectNation(n.id)}
                role="button"
                tabIndex={0}
                onKeyDown={(e) => {
                  if (e.key === 'Enter' || e.key === ' ') onSelectNation(n.id);
                }}
              >
                <h3>{n.name}</h3>
                {n.is_paused && <span className="badge">Paused</span>}
              </div>
            ))}
          </div>
        )}
      </main>

      {showCreate && (
        <div className="modal-overlay" onClick={closeCreate}>
          <div className="modal-card" onClick={(e) => e.stopPropagation()}>
            <h3>Create a New Nation</h3>
            <form onSubmit={handleCreate} className="auth-form">
              <div className="field">
                <span>Nation Name</span>
                <input
                  type="text"
                  value={nationName}
                  onChange={(e) => setNationName(e.target.value)}
                  placeholder="e.g. Eldoria"
                  autoFocus
                  maxLength={40}
                  disabled={creating}
                />
              </div>
              {createError && <p className="auth-error">{createError}</p>}
              <div className="modal-actions">
                <button
                  type="button"
                  className="cancel-button"
                  onClick={closeCreate}
                  disabled={creating}
                >
                  Cancel
                </button>
                <button
                  type="submit"
                  className="auth-button"
                  disabled={creating || !nationName.trim()}
                >
                  {creating ? 'Creating...' : 'Create Nation'}
                </button>
              </div>
            </form>
          </div>
        </div>
      )}
    </div>
  );
}
