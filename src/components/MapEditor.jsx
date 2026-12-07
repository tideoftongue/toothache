import { useEffect, useRef, useState } from 'react';

const HEX_SIZE = 38;
const HEX_WIDTH = Math.sqrt(3) * HEX_SIZE; // ~65.8px
const HEX_HEIGHT = 2 * HEX_SIZE;            // 76px
const ROW_STEP = 1.5 * HEX_SIZE;            // 57px
const MAX_MAP_COORD = 35000;

const BRUSHES = [
    { radius: 0, tiles: 1 },
    { radius: 1, tiles: 7 },
    { radius: 2, tiles: 19 },
];

function getHexPixelPosition(q, r) {
    const rowParity = ((r % 2) + 2) % 2;
    const x = q * HEX_WIDTH + rowParity * (HEX_WIDTH * 0.5);
    const y = r * ROW_STEP;
    return { left: x, top: y };
}

function pixelToOffset(px, py) {
    const r = Math.round((py - HEX_SIZE) / ROW_STEP);
    const rowParity = ((r % 2) + 2) % 2;
    const q = Math.round((px - HEX_WIDTH * 0.5 - rowParity * HEX_WIDTH * 0.5) / HEX_WIDTH);
    return { q, r };
}

function hexFootprint(centerQ, centerR, radius) {
    const centerAxialQ = centerQ - (centerR - (centerR & 1)) * 0.5;
    const coords = [];

    for (let dq = -radius; dq <= radius; dq++) {
        const minDr = Math.max(-radius, -dq - radius);
        const maxDr = Math.min(radius, -dq + radius);
        for (let dr = minDr; dr <= maxDr; dr++) {
            const axialQ = centerAxialQ + dq;
            const axialR = centerR + dr;
            const offsetQ = axialQ + (axialR - (axialR & 1)) * 0.5;
            coords.push({ q: offsetQ, r: axialR });
        }
    }

    return coords;
}

export default function MapEditor({ onBack }) {
    const [tiles, setTiles] = useState([]);
    const [draftStrokes, setDraftStrokes] = useState([]);
    const [saving, setSaving] = useState(false);
    const [zoom, setZoom] = useState(1);
    const [pan, setPan] = useState({ x: 0, y: 0 });
    const [isPanning, setIsPanning] = useState(false);
    const [brushRadius, setBrushRadius] = useState(0);
    const [loading, setLoading] = useState(true);
    const [notice, setNotice] = useState('');

    const viewportRef = useRef(null);
    const gestureRef = useRef(null);
    const persistedKeys = new Set(tiles.map((tile) => `${tile.q},${tile.r}`));
    const draftTiles = draftStrokes.flatMap((stroke) => stroke.tiles).filter((tile) => !persistedKeys.has(`${tile.q},${tile.r}`));
    const draftKeys = new Set(draftTiles.map((tile) => `${tile.q},${tile.r}`));
    const previewTiles = new Map(tiles.map((tile) => [`${tile.q},${tile.r}`, tile]));
    draftTiles.forEach((tile) => previewTiles.set(`${tile.q},${tile.r}`, { ...tile, draft: true }));

    async function loadMap() {
        setLoading(true);
        try {
            const res = await fetch('/api/map', { credentials: 'include' });
            const data = await res.json();
            if (!res.ok) throw new Error(data.error || 'Failed to load map');
            setTiles(data.tiles || []);
            if (data.tiles?.length && viewportRef.current) {
                const bounds = data.tiles.reduce((current, tile) => {
                    const point = getHexPixelPosition(tile.q, tile.r);
                    return {
                        left: Math.min(current.left, point.left),
                        right: Math.max(current.right, point.left + HEX_WIDTH),
                        top: Math.min(current.top, point.top),
                        bottom: Math.max(current.bottom, point.top + HEX_HEIGHT),
                    };
                }, { left: Infinity, right: -Infinity, top: Infinity, bottom: -Infinity });
                const centerX = (bounds.left + bounds.right) * 0.5;
                const centerY = (bounds.top + bounds.bottom) * 0.5;
                setPan({
                    x: viewportRef.current.clientWidth * 0.5 - centerX * zoom,
                    y: viewportRef.current.clientHeight * 0.5 - centerY * zoom,
                });
            }
        } catch (err) {
            setNotice(err.message);
        } finally {
            setLoading(false);
        }
    }

    useEffect(() => {
        loadMap();
    }, []);

    function paintAtPointer(e, gesture) {
        const rect = viewportRef.current.getBoundingClientRect();
        const worldX = (e.clientX - rect.left - pan.x) / zoom;
        const worldY = (e.clientY - rect.top - pan.y) / zoom;
        const { q, r } = pixelToOffset(worldX, worldY);
        if (q < -MAX_MAP_COORD || q > MAX_MAP_COORD || r < -MAX_MAP_COORD || r > MAX_MAP_COORD) {
            setNotice(`Map coordinates are limited to ±${MAX_MAP_COORD}.`);
            return;
        }
        const cellKey = `${q},${r}`;
        if (gesture.lastCellKey === cellKey) return;
        gesture.lastCellKey = cellKey;

        const footprint = hexFootprint(q, r, brushRadius);
        if (footprint.some((tile) => tile.q < -MAX_MAP_COORD || tile.q > MAX_MAP_COORD || tile.r < -MAX_MAP_COORD || tile.r > MAX_MAP_COORD)) {
            setNotice(`Brush would exceed map bounds (±${MAX_MAP_COORD}).`);
            return;
        }
        for (const tile of footprint)
            gesture.strokeTiles.set(`${tile.q},${tile.r}`, tile);

        const strokeTiles = [...gesture.strokeTiles.values()];
        setDraftStrokes((strokes) => strokes.map((stroke) =>
            stroke.id === gesture.strokeId ? { ...stroke, tiles: strokeTiles } : stroke
        ));
    }

    function handlePointerDown(e) {
        if (e.target.closest('.editor-sidebar')) return;
        if (e.button !== 0 && e.button !== 1) return;
        e.preventDefault();
        e.currentTarget.setPointerCapture(e.pointerId);
        const gesture = {
            pointerId: e.pointerId,
            mode: e.button === 1 ? 'pan' : 'paint',
            startX: e.clientX,
            startY: e.clientY,
            panX: pan.x,
            panY: pan.y,
            moved: false,
        };
        if (gesture.mode === 'paint') {
            gesture.strokeId = `${Date.now()}-${Math.random()}`;
            gesture.strokeTiles = new Map();
            gesture.lastCellKey = null;
            gesture.lastClient = { x: e.clientX, y: e.clientY };
            setDraftStrokes((strokes) => [...strokes, { id: gesture.strokeId, tiles: [] }]);
            paintAtPointer(e, gesture);
        }
        gestureRef.current = gesture;
    }

    function handlePointerMove(e) {
        const gesture = gestureRef.current;
        if (!gesture || gesture.pointerId !== e.pointerId) return;
        if (gesture.mode === 'paint') {
            const last = gesture.lastClient;
            const dx = e.clientX - last.x;
            const dy = e.clientY - last.y;
            const steps = Math.max(1, Math.ceil(Math.hypot(dx, dy) / (HEX_WIDTH * zoom * 0.45)));
            for (let step = 1; step <= steps; step++) {
                paintAtPointer({
                    clientX: last.x + dx * step / steps,
                    clientY: last.y + dy * step / steps,
                }, gesture);
            }
            gesture.lastClient = { x: e.clientX, y: e.clientY };
            return;
        }
        const dx = e.clientX - gesture.startX;
        const dy = e.clientY - gesture.startY;
        if (Math.hypot(dx, dy) > 4) {
            gesture.moved = true;
            setIsPanning(true);
            setPan({ x: gesture.panX + dx, y: gesture.panY + dy });
        }
    }

    function handlePointerUp(e) {
        const gesture = gestureRef.current;
        if (!gesture || gesture.pointerId !== e.pointerId) return;
        gestureRef.current = null;
        setIsPanning(false);
    }

    useEffect(() => {
        const viewport = viewportRef.current;
        if (!viewport) return undefined;

        function handleWheel(e) {
            e.preventDefault();
            const rect = viewport.getBoundingClientRect();
            const cursorX = e.clientX - rect.left;
            const cursorY = e.clientY - rect.top;
            const worldX = (cursorX - pan.x) / zoom;
            const worldY = (cursorY - pan.y) / zoom;
            const nextZoom = Math.min(Math.max(0.35, zoom * Math.exp(-e.deltaY * 0.001)), 2.5);
            setZoom(nextZoom);
            setPan({ x: cursorX - worldX * nextZoom, y: cursorY - worldY * nextZoom });
        }

        viewport.addEventListener('wheel', handleWheel, { passive: false });
        return () => viewport.removeEventListener('wheel', handleWheel);
    }, [pan, zoom]);

    useEffect(() => {
        if (draftKeys.size > 0)
            setNotice(`Previewing ${draftKeys.size} unsaved tile(s). Save to publish them to the World Map.`);
    }, [draftKeys.size]);

    function undoLastStroke() {
        setDraftStrokes((strokes) => strokes.slice(0, -1));
        setNotice('Undid the last unsaved brush stroke.');
    }

    async function saveDraft() {
        const uniqueDrafts = [...new Map(draftTiles.map((tile) => [`${tile.q},${tile.r}`, { q: tile.q, r: tile.r }])).values()];
        if (uniqueDrafts.length === 0) return;
        setSaving(true);
        try {
            const response = await fetch('/api/admin/map/paint', {
                method: 'POST',
                headers: { 'Content-Type': 'application/json' },
                credentials: 'include',
                body: JSON.stringify({ tiles: uniqueDrafts }),
            });
            const body = await response.json().catch(() => null);
            if (!response.ok) throw new Error(body?.error || 'Failed to save map changes');
            setDraftStrokes([]);
            setNotice(`Saved ${body.count} new tile(s). They are now visible on the World Map.`);
            await loadMap();
        } catch (err) {
            setNotice(`Save failed: ${err.message}`);
        } finally {
            setSaving(false);
        }
    }

    return (
        <div className="map-editor-shell">
            <aside className="editor-sidebar">
                <button className="map-editor-back" onClick={onBack}>
                    ← Back to Dashboard
                </button>
                <h2>Map Editor</h2>
                <p className="map-editor-help">
                    Left-drag paints. Middle-drag pans. Wheel zooms around the pointer. Coordinates are bounded to ±35,000.
                </p>

                <div className="brush-selector">
                    <label>Brush Size</label>
                    <div className="brush-options">
                        {BRUSHES.map(({ radius, tiles }) => (
                            <button
                                key={radius}
                                type="button"
                                className={`map-editor-brush ${brushRadius === radius ? 'selected' : ''}`}
                                onClick={() => setBrushRadius(radius)}
                            >
                                {tiles} hex{tiles === 1 ? '' : 'es'}
                            </button>
                        ))}
                    </div>
                </div>

                <div className="map-editor-zoom">
                    <span>Zoom: {Math.round(zoom * 100)}%</span>
                    <div>
                        <button type="button" onClick={() => setZoom((z) => Math.max(0.35, z - 0.2))}>−</button>
                        <button type="button" onClick={() => setZoom((z) => Math.min(2.5, z + 0.2))}>+</button>
                        <button type="button" onClick={() => loadMap()}>Center map</button>
                    </div>
                </div>

                <div className="map-editor-actions">
                    <span>{draftKeys.size} unsaved tile(s)</span>
                    <button type="button" onClick={undoLastStroke} disabled={draftStrokes.length === 0 || saving}>Undo stroke</button>
                    <button type="button" onClick={() => { setDraftStrokes([]); setNotice('Discarded unsaved map changes.'); }} disabled={draftStrokes.length === 0 || saving}>Discard</button>
                    <button type="button" className="save-map-button" onClick={saveDraft} disabled={draftKeys.size === 0 || saving}>
                        {saving ? 'Saving…' : `Save ${draftKeys.size} tile(s)`}
                    </button>
                </div>

                {notice && <div className="p-2 bg-gray-100 text-xs rounded text-gray-700 mt-auto">{notice}</div>}
            </aside>

            <main
                className={`map-editor-canvas ${isPanning ? 'panning' : ''}`}
                ref={viewportRef}
                onPointerDown={handlePointerDown}
                onPointerMove={handlePointerMove}
                onPointerUp={handlePointerUp}
                onPointerCancel={handlePointerUp}
                onContextMenu={(event) => event.preventDefault()}
            >
                <div
                    className="map-editor-world"
                    style={{
                        transform: `translate(${pan.x}px, ${pan.y}px) scale(${zoom})`,
                        transformOrigin: '0 0',
                        width: '5000px',
                        height: '5000px',
                    }}
                >
                    {loading ? (
                        <div className="absolute top-1/2 left-1/2 -translate-x-1/2 -translate-y-1/2 text-gray-400">Loading grid...</div>
                    ) : (
                        [...previewTiles.values()].map((tile) => {
                            const pos = getHexPixelPosition(tile.q, tile.r);
                            return (
                                <div
                                    key={tile.id || `${tile.q}-${tile.r}`}
                                    /* Painted tiles get a solid white background and clear border */
                                    className={`map-editor-hex absolute flex flex-col items-center justify-center select-none pointer-events-none ${tile.draft ? 'map-editor-hex-draft' : ''}`}
                                    style={{
                                        left: `${pos.left}px`,
                                        top: `${pos.top}px`,
                                        width: `${HEX_WIDTH}px`,
                                        height: `${HEX_HEIGHT}px`,
                                    }}
                                    title={`Painted Tile (${tile.q}, ${tile.r})`}
                                >
                                    <span className="text-[10px] font-mono text-slate-500 font-medium">
                                        {tile.q}, {tile.r}
                                    </span>
                                </div>
                            );
                        })
                    )}
                </div>
            </main>
        </div>
    );
}