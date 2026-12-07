import { useEffect, useState, useCallback } from 'react';

function formatTimestamp(value) {
	if (!value) return 'Unknown time';
	return new Date(value).toLocaleString(undefined, {
		month: 'short',
		day: 'numeric',
		hour: 'numeric',
		minute: '2-digit',
	});
}

export default function AdminPanel({ onBack, onOpenMapEditor }) {
	const [actions, setActions] = useState([]);
	const [loading, setLoading] = useState(true);
	const [error, setError] = useState('');
	const [reviewing, setReviewing] = useState(null);
	const [reason, setReason] = useState('');
	const [reviewError, setReviewError] = useState('');
	const [wars, setWars] = useState([]);
	const [battles, setBattles] = useState([]);
	const [audit, setAudit] = useState([]);
	const [diplomacyError, setDiplomacyError] = useState('');
	const [diplomacyReview, setDiplomacyReview] = useState(null);
	const [diplomacyReason, setDiplomacyReason] = useState('');
	const [ticking, setTicking] = useState(false);
	const [tickResult, setTickResult] = useState(null);
	const [mapRefreshKey, setMapRefreshKey] = useState(0);

	// actions
	async function loadActions() {
		setLoading(true);
		setError('');

		try {
			const response = await fetch('/api/admin/actions?status=pending');
			const body = await response.json().catch(() => null);

			if (response.status === 403)
				throw new Error('This account is not an admin.');
			if (!response.ok)
				throw new Error(body?.error || 'Failed to load admin actions');

			setActions(body?.data || []);
		} catch (requestError) {
			setError(requestError.message);
		} finally {
			setLoading(false);
		}
	}

	useEffect(() => {
		loadActions();
		loadDiplomacy();
	}, []);

	// diplomacy
	async function loadDiplomacy() {
		try {
			const [warResponse, battleResponse, auditResponse] = await Promise.all([
				fetch('/api/admin/diplomacy/wars'),
				fetch('/api/admin/diplomacy/battles'),
				fetch('/api/admin/diplomacy/audit'),
			]);
			const [warBody, battleBody, auditBody] = await Promise.all([
				warResponse.json(), battleResponse.json(), auditResponse.json(),
			]);
			if (!warResponse.ok || !battleResponse.ok || !auditResponse.ok)
				throw new Error(warBody?.error || battleBody?.error || auditBody?.error || 'Failed to load diplomacy review');
			setWars(warBody.data || []);
			setBattles(battleBody.data || []);
			setAudit(auditBody.data || []);
		} catch (requestError) {
			setDiplomacyError(requestError.message);
		}
	}

	async function mutateDiplomacy(kind, item, status, metrics = {}) {
		setDiplomacyReview({ kind, item, status, metrics });
		setDiplomacyReason('');
	}

	async function submitDiplomacyReview(event) {
		event.preventDefault();
		if (!diplomacyReview || !diplomacyReason.trim()) return;

		const response = await fetch(`/api/admin/diplomacy/${diplomacyReview.kind}s/${diplomacyReview.item.id}`, {
			method: 'PATCH',
			headers: { 'Content-Type': 'application/json' },
			body: JSON.stringify({ status: diplomacyReview.status, reason: diplomacyReason.trim() }),
		});
		const body = await response.json().catch(() => null);
		if (!response.ok) {
			setDiplomacyError(body?.error || 'Diplomacy mutation failed');
			return;
		}
		setDiplomacyReview(null);
		loadDiplomacy();
	}

	function openReview(action, status) {
		setReviewing({ action, status });
		setReason('');
		setReviewError('');
	}

	async function submitReview(event) {
		event.preventDefault();
		if (!reviewing) return;

		setReviewError('');
		try {
			const response = await fetch(`/api/admin/actions/${reviewing.action.id}`, {
				method: 'PATCH',
				headers: { 'Content-Type': 'application/json' },
				body: JSON.stringify({ status: reviewing.status, reason: reason.trim() }),
			});
			const body = await response.json().catch(() => null);

			if (!response.ok)
				throw new Error(body?.error || 'Review failed');

			setActions((current) => current.filter((action) => action.id !== reviewing.action.id));
			setReviewing(null);
		} catch (requestError) {
			setReviewError(requestError.message);
		}
	}
	// tick manual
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

			await Promise.all([loadActions(), loadDiplomacy()]);
		} catch (e) {
			setTickResult({ error: e.message });
		} finally {
			setTicking(false);
		}
	}

	// page
	return (
		<div className="dashboard">
			<header className="dashboard-header">
				<button className="back-button" onClick={onBack}>← Back</button>
				<div className="header-right flex items-center gap-3">
					<button
						className="bg-purple-600 hover:bg-purple-700 text-white px-3 py-1.5 rounded text-sm font-semibold transition"
						onClick={onOpenMapEditor}
					>
						🗺️ Open Map Editor
					</button>

					<button className="refresh-button" onClick={loadActions} disabled={loading}>
						{loading ? 'Refreshing...' : 'Refresh'}
					</button>

					<button
						className="tick-button"
						onClick={handleTick}
						disabled={ticking}
					>
						{ticking ? 'Processing...' : 'Run Tick'}
					</button>
				</div>
			</header>

			<main className="dashboard-main">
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

				<div className="section-header">
					<div>
						<h2>Action Review</h2>
						<p className="muted">Pending actions require a decision before the next tick.</p>
					</div>
					<span className="admin-count">{actions.length} pending</span>
				</div>

				{error && <p className="auth-error">{error}</p>}
				{!loading && !error && actions.length === 0 && (
					<div className="empty-state"><p>No actions await review.</p></div>
				)}

				<div className="admin-action-list">
					{actions.map((action) => (
						<article className="admin-action-card" key={action.id}>
							<div>
								<div className="admin-action-heading">
									<strong>{action.type}</strong>
									<span className="action-status-badge action-pending">pending</span>
								</div>
								<p className="muted">Nation #{action.nation_id}</p>
								<p className="admin-action-payload">{JSON.stringify(action.payload || {})}</p>
								<p className="action-time">Submitted {formatTimestamp(action.submitted_at)}</p>
							</div>
							<div className="admin-action-controls">
								<button className="approve-button" onClick={() => openReview(action, 'accepted')}>
									Accept
								</button>
								<button className="reject-button" onClick={() => openReview(action, 'rejected')}>
									Reject
								</button>
							</div>
						</article>
					))}
				</div>

				<section className="admin-diplomacy-section">
					<div className="section-header"><div><h2>Diplomacy Oversight</h2><p className="muted">Nations propose; admins regulate.</p></div><button className="refresh-button" onClick={loadDiplomacy}>Refresh</button></div>
					{diplomacyError && <p className="auth-error">{diplomacyError}</p>}
					<h3>Wars</h3>
					{wars.map((war) => (
						<article className="admin-action-card" key={war.id}>
							<div><strong>{war.init_nation?.name || `Nation #${war.init_nation_id}`} vs {war.targ_nation?.name || `Nation #${war.targ_nation_id}`}</strong><p className="muted">Status: {war.status}</p></div>
							<div className="admin-action-controls">
								{war.status === 'pending' && <><button className="approve-button" onClick={() => mutateDiplomacy('war', war, 'active')}>Approve</button><button className="reject-button" onClick={() => mutateDiplomacy('war', war, 'rejected')}>Reject</button></>}
								{war.status === 'active' && <><button className="reject-button" onClick={() => mutateDiplomacy('war', war, 'ended')}>End</button><button className="reject-button" onClick={() => mutateDiplomacy('war', war, 'removed')}>Remove</button></>}
							</div>
						</article>
					))}
					<h3>Battles</h3>
					{battles.map((battle) => (
						<article className="admin-action-card" key={battle.id}>
							<div><strong>{battle.attacker?.name || `Nation #${battle.attacker_nation_id}`} vs {battle.defender?.name || `Nation #${battle.defender_nation_id}`}</strong><p className="muted">War: {battle.war?.init_nation?.name || `Nation #${battle.war?.init_nation_id}`} vs {battle.war?.targ_nation?.name || `Nation #${battle.war?.targ_nation_id}`}</p><p className="muted">Status: {battle.status} · {battle.buildings_destroyed} buildings destroyed · {battle.destroyed_percentage}% destroyed</p></div>
							<div className="admin-action-controls">
								{battle.status === 'pending' && <><button className="approve-button" onClick={() => mutateDiplomacy('battle', battle, 'approved')}>Approve</button><button className="reject-button" onClick={() => mutateDiplomacy('battle', battle, 'rejected')}>Reject</button></>}
								{battle.status === 'approved' && <><button className="approve-button" onClick={() => mutateDiplomacy('battle', battle, 'resolved')}>Resolve</button><button className="reject-button" onClick={() => mutateDiplomacy('battle', battle, 'removed')}>Remove</button></>}
							</div>
						</article>
					))}
					<h3>Audit History</h3>
					<div className="admin-audit-list">{audit.map((entry) => <p className="muted" key={entry.id}>{entry.entity_type} {entry.entity_id}: {entry.previous_status} → {entry.new_status} · {entry.reason}</p>)}</div>
				</section>
			</main>

			{reviewing && (
				<div className="modal-overlay" onClick={() => setReviewing(null)}>
					<div className="modal-card" onClick={(event) => event.stopPropagation()}>
						<h3>{reviewing.status === 'accepted' ? 'Accept action' : 'Reject action'}</h3>
						<p className="muted">
							{reviewing.status === 'accepted'
								? 'Accepted actions are applied on the next weekly or forced tick.'
								: 'Rejected actions do not consume purchased inventory.'}
							{' '}A reason is required and will be stored in the audit history.
						</p>
						<form className="auth-form" onSubmit={submitReview}>
							<label className="field">
								<span>Reason</span>
								<textarea value={reason} onChange={(event) => setReason(event.target.value)} required rows="4" autoFocus />
							</label>
							{reviewError && <p className="auth-error">{reviewError}</p>}
							<div className="modal-actions">
								<button type="button" className="cancel-button" onClick={() => setReviewing(null)}>Cancel</button>
								<button type="submit" className={reviewing.status === 'accepted' ? 'approve-button' : 'reject-button'}>
									Confirm
								</button>
							</div>
						</form>
					</div>
				</div>
			)}

			{diplomacyReview && (
				<div className="modal-overlay" onClick={() => setDiplomacyReview(null)}>
					<div className="modal-card" onClick={(event) => event.stopPropagation()}>
						<h3>{diplomacyReview.status} {diplomacyReview.kind}</h3>
						<p className="muted">Record the administrative reason for this decision.</p>
						<form className="auth-form" onSubmit={submitDiplomacyReview}>
							<label className="field">
								<span>Reason</span>
								<textarea value={diplomacyReason} onChange={(event) => setDiplomacyReason(event.target.value)} required rows="4" autoFocus />
							</label>
							<div className="modal-actions">
								<button type="button" className="cancel-button" onClick={() => setDiplomacyReview(null)}>Cancel</button>
								<button type="submit" className={diplomacyReview.status === 'rejected' || diplomacyReview.status === 'removed' ? 'reject-button' : 'approve-button'}>Confirm</button>
							</div>
						</form>
					</div>
				</div>
			)}
		</div>
	);
}