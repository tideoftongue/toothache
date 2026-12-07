import { useState, useEffect, useCallback } from 'react';

export default function DiplomacyForm({ onBack }) {
    const [userNationId, setUserNationId] = useState(null);
    const [wars, setWars] = useState([]);
    const [allNations, setAllNations] = useState([]);
    const [selectedTarget, setSelectedTarget] = useState('');
    const [loading, setLoading] = useState(true);
    const [refreshing, setRefreshing] = useState(false);
    const [notice, setNotice] = useState('');
    const [declaring, setDeclaring] = useState(false);
    const [battleRecords, setBattleRecords] = useState({});
    const [battleLoading, setBattleLoading] = useState(false);

    useEffect(() => {
        fetch('/api/diplomacy/nations', { credentials: 'include', cache: 'no-store' })
            .then(async (res) => {
                const data = await res.json().catch(() => null);
                if (!res.ok) throw new Error(`${res.status} ${data?.error || 'Failed to load nations list'}`);
                return data;
            })
            .then((data) => setAllNations(Array.isArray(data) ? data : data.nations || []))
            .catch((err) => setNotice(err.message));
    }, []);

    const fetchWars = useCallback(async (isRefresh = false) => {
        if (isRefresh) setRefreshing(true);
        try {
            const res = await fetch('/api/diplomacy/wars', { credentials: 'include', cache: 'no-store' });
            const data = await res.json().catch(() => null);
            if (!res.ok) throw new Error(`${res.status} ${data?.error || 'Failed to load diplomacy records'}`);
            
            setWars(data.wars || []);
            setUserNationId(data.userNationId);
        } catch (err) {
            console.error(err);
            setNotice(err.message);
        } finally {
            setLoading(false);
            setRefreshing(false);
        }
    }, []);

    useEffect(() => {
        fetchWars();
    }, [fetchWars]);

    useEffect(() => {
        wars.filter((war) => war.status === 'active').forEach((war) => loadBattles(war.id));
    }, [wars]);

    const handleDeclareWar = async (e) => {
        e.preventDefault();
        if (!selectedTarget) return;

        setDeclaring(true);
        setNotice('');
        try {
            const res = await fetch('/api/diplomacy/wars', {
                method: 'POST',
                headers: { 'Content-Type': 'application/json' },
                credentials: 'include',
                body: JSON.stringify({ targetNationId: Number(selectedTarget) }),
            });

            const result = await res.json();
            if (!res.ok) throw new Error(result.error);

            setNotice('War declaration sent successfully!');
            setSelectedTarget('');
            fetchWars(true);
        } catch (err) {
            setNotice(err.message);
        } finally {
            setDeclaring(false);
        }
    };

    const handleUpdateWarStatus = async (warId, status) => {
        try {
            const res = await fetch(`/api/diplomacy/wars/${warId}`, {
                method: 'PATCH',
                headers: { 'Content-Type': 'application/json' },
                credentials: 'include',
                body: JSON.stringify({ status }),
            });
            const result = await res.json();
            if (!res.ok) throw new Error(result.error);

            fetchWars(true);
        } catch (err) {
            setNotice(err.message);
        }
    };

    async function loadBattles(warId) {
        setBattleLoading(true);
        try {
            const res = await fetch(`/api/diplomacy/wars/${warId}/battles`, { credentials: 'include' });
            const body = await res.json().catch(() => null);
            if (!res.ok) throw new Error(body?.error || 'Failed to load battles');
            setBattleRecords((current) => ({ ...current, [warId]: body }));
        } catch (err) {
            setNotice(err.message);
        } finally {
            setBattleLoading(false);
        }
    }

    async function initiateBattle(war) {
        setBattleLoading(true);
        try {
            const res = await fetch(`/api/diplomacy/wars/${war.id}/battles`, {
                method: 'POST',
                credentials: 'include',
            });
            const body = await res.json().catch(() => null);
            if (!res.ok) throw new Error(body?.error || 'Failed to initiate battle');
            setNotice('Battle proposal submitted for admin review.');
            await loadBattles(war.id);
        } catch (err) {
            setNotice(err.message);
        } finally {
            setBattleLoading(false);
        }
    }

    const incomingInbox = wars.filter(w => w.status === 'pending' && String(w.targ_nation_id) === String(userNationId));
    const outgoingProposals = wars.filter(w => w.status === 'pending' && String(w.init_nation_id) === String(userNationId));
    const activeConflicts = wars.filter(w => w.status === 'active');

    return (
        <div className="dashboard">
            <header className="dashboard-header">
                <button className="back-button" onClick={onBack}>← Back</button>
                <button className="refresh-button" onClick={() => fetchWars(true)} disabled={refreshing}>
                    {refreshing ? 'Refreshing...' : '↻ Refresh'}
                </button>
            </header>

            <main className="dashboard-main space-y-6">
                <h2>Diplomacy & Warfare Command</h2>
                {notice && <p className="auth-error text-red-400">{notice}</p>}

                {loading ? (
                    <p className="muted">Loading diplomacy data...</p>
                ) : (
                    <>
                        {/* declare war */}
                        <div className="p-4 bg-gray-800 rounded">
                            <h3 className="text-md font-semibold mb-2">Declare War</h3>
                            <form onSubmit={handleDeclareWar} className="flex gap-2">
                                <select
                                    value={selectedTarget}
                                    onChange={(e) => setSelectedTarget(e.target.value)}
                                    className="bg-gray-700 text-white p-2 rounded text-sm flex-1"
                                    disabled={declaring}
                                >
                                    <option value="">Select target nation...</option>
                                    {allNations
                                        .filter(n => n.id !== userNationId)
                                        .map((n) => (
                                            <option key={n.id} value={n.id}>
                                                {n.name} (ID: {n.id})
                                            </option>
                                        ))}
                                </select>
                                <button
                                    type="submit"
                                    disabled={declaring || !selectedTarget}
                                    className="px-4 py-2 bg-red-600 hover:bg-red-700 text-xs rounded font-semibold text-white"
                                >
                                    {declaring ? 'Declaring...' : 'Declare War'}
                                </button>
                            </form>
                        </div>

                        {/* incoming diplomacy actions */}
                        <div className="p-4 bg-gray-800 rounded space-y-3">
                            <h3 className="text-md font-semibold text-yellow-400">War Inbox (Incoming Proposals)</h3>
                            {incomingInbox.length === 0 ? (
                                <p className="text-sm text-gray-400">No incoming war declarations.</p>
                            ) : (
                                incomingInbox.map((war) => (
                                    <div key={war.id} className="flex justify-between items-center bg-gray-700 p-3 rounded">
                                        <p className="text-sm">
                                            <strong className="text-red-400">{war.init_nation?.name || `Nation #${war.init_nation_id}`}</strong> has declared war on you!
                                        </p>
                                        <div className="flex gap-2">
                                            <button
                                                onClick={() => handleUpdateWarStatus(war.id, 'active')}
                                                className="px-3 py-1 bg-green-600 hover:bg-green-700 text-xs rounded font-semibold text-white"
                                            >
                                                Accept
                                            </button>
                                            <button
                                                onClick={() => handleUpdateWarStatus(war.id, 'rejected')}
                                                className="px-3 py-1 bg-gray-600 hover:bg-gray-700 text-xs rounded font-semibold text-white"
                                            >
                                                Reject
                                            </button>
                                        </div>
                                    </div>
                                ))
                            )}
                        </div>

                        <div className="p-4 bg-gray-800 rounded space-y-3">
                            <h3 className="text-md font-semibold text-blue-400">Outgoing Proposals</h3>
                            {outgoingProposals.length === 0 ? (
                                <p className="text-sm text-gray-400">No pending outgoing proposals.</p>
                            ) : (
                                outgoingProposals.map((war) => (
                                    <div key={war.id} className="bg-gray-700 p-3 rounded">
                                        <p className="text-sm">
                                            Proposal sent to <strong>{war.targ_nation?.name || `Nation #${war.targ_nation_id}`}</strong>.
                                        </p>
                                        <p className="text-xs text-gray-400 mt-1">Awaiting their response.</p>
                                    </div>
                                ))
                            )}
                        </div>

                        {/* active wars */}
                        <div className="p-4 bg-gray-800 rounded space-y-3">
                            <h3 className="text-md font-semibold text-red-500">Active Conflicts</h3>
                            {activeConflicts.length === 0 ? (
                                <p className="text-sm text-gray-400">No ongoing wars.</p>
                            ) : (
                                activeConflicts.map((war) => (
                                    <div key={war.id} className="flex justify-between items-center bg-gray-700 p-3 rounded border-l-4 border-red-500">
                                        <div>
                                            <p className="font-medium text-sm">
                                                {war.init_nation?.name || `Nation #${war.init_nation_id}`} VS {war.targ_nation?.name || `Nation #${war.targ_nation_id}`}
                                            </p>
                                            <p className="text-xs text-gray-400 mt-1">Status: Active War Operational</p>
                                        </div>
                                        <button
                                            onClick={() => initiateBattle(war)}
                                            disabled={battleLoading}
                                            className="px-3 py-1 bg-red-600 hover:bg-red-700 text-xs rounded font-semibold text-white"
                                        >
                                            Initiate Battle
                                        </button>
                                        {battleRecords[war.id]?.summary && (
                                            <div className="text-xs text-gray-400 mt-2">
                                                <p>Battles: {battleRecords[war.id].summary.battles} · Buildings destroyed: {battleRecords[war.id].summary.buildingsDestroyed} · Destroyed: {Number(battleRecords[war.id].summary.destroyedPercentage).toFixed(1)}%</p>
                                                {(battleRecords[war.id].battles || []).map((battle) => (
                                                    <p key={battle.id}>Battle {battle.id.slice(0, 8)} · {battle.status} · {battle.buildings_destroyed} buildings destroyed · {battle.destroyed_percentage}%</p>
                                                ))}
                                            </div>
                                        )}
                                    </div>
                                ))
                            )}
                        </div>
                    </>
                )}
            </main>

        </div>
    );
}