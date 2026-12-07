import { useState, useEffect } from 'react';
import { useSession } from './lib/auth-client.js';
import AuthForm from './components/AuthForm.jsx';
import Dashboard from './components/Dashboard.jsx';
import AdminPanel from './components/AdminPanel.jsx';
import NationDetail from './components/NationDetail.jsx';
import WorldMap from './components/WorldMap.jsx';
import DiplomacyForm from './components/DiplomacyForm.jsx';
import MapEditor from './components/MapEditor.jsx';
import Shop from './components/Shop.jsx';

export default function App() {
  const { data: session, isPending } = useSession();
  const [authed, setAuthed] = useState(false);
  const [selectedNationId, setSelectedNationId] = useState(null);
  const [view, setView] = useState('dashboard');
  const [mapShopMode, setMapShopMode] = useState('');

  useEffect(() => {
    if (session) setAuthed(true);
  }, [session]);

  if (isPending) {
    return (
      <div className="loading-screen">
        <p>Loading...</p>
      </div>
    );
  }

  if (!authed)
    return <AuthForm onAuthed={() => setAuthed(true)} />;

  if (selectedNationId) {
    return (
      <NationDetail
        nationId={selectedNationId}
        onBack={() => setSelectedNationId(null)}
      />
    );
  }

  if (view === 'admin')
    return (
      <AdminPanel 
        onBack={() => setView('dashboard')} 
        onOpenMapEditor={() => setView('map-editor')} 
      />
    );

  if (view === 'map-editor')
    return <MapEditor onBack={() => setView('admin')} />;

  if (view === 'map')
    return (
      <WorldMap
        onBack={() => { setMapShopMode(''); setView('dashboard'); }}
        initialShopMode={mapShopMode}
      />
    );

  if (view === 'diplomacy')
    return <DiplomacyForm onBack={() => setView('dashboard')} />;

  if (view === 'shop')
    return (
      <Shop
        onBack={() => setView('dashboard')}
        onOpenMap={(itemCode) => { setMapShopMode(itemCode); setView('map'); }}
      />
    );


  return (
    <Dashboard
      session={session}
      onSelectNation={setSelectedNationId}
      onAdmin={() => setView('admin')}
      onMap={() => setView('map')}
      onShop={() => setView('shop')}
      onDiplomacy={() => setView('diplomacy')}
    />
  );
}
