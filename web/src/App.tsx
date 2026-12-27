import { BrowserRouter, Navigate, Outlet, Route, Routes } from 'react-router'
import { supabase } from './lib/supabase'
import { useSession } from './lib/useSession'
import { Home } from './pages/Home'
import { MedicationDetails } from './pages/MedicationDetails'
import { MedicationForm } from './pages/MedicationForm'
import { Medications } from './pages/Medications'
import { Login } from './pages/Login'
import { RecipientForm } from './pages/RecipientForm'
import { ResetPassword } from './pages/ResetPassword'
import { Signup } from './pages/Signup'

function Shell() {
  return (
    <>
      <header>
        <span className="brand">Opieka</span>
        <button className="secondary" onClick={() => void supabase.auth.signOut({ scope: 'local' })}>Wyloguj się</button>
      </header>
      <main>
        <Outlet />
      </main>
    </>
  )
}

export default function App() {
  const session = useSession()
  if (session === undefined) return <p className="loading" role="status">Wczytuję…</p>
  return (
    <BrowserRouter>
      <Routes>
        {/* Open in both states: a correct code signs in before the new password is saved. */}
        <Route path="/haslo" element={<ResetPassword />} />
        {session ? (
          // The key drops one user's data from the screen when another signs in.
          <Route key={session.user.id} element={<Shell />}>
            <Route path="/" element={<Home />} />
            <Route path="/osoba/nowa" element={<RecipientForm key="new" />} />
            <Route path="/osoba/:id" element={<RecipientForm key="edit" />} />
            <Route path="/osoba/:id/leki" element={<Medications />} />
            <Route path="/osoba/:id/leki/nowy" element={<MedicationForm key="new" />} />
            <Route path="/osoba/:id/leki/:medicationId" element={<MedicationDetails />} />
            <Route path="/osoba/:id/leki/:medicationId/edytuj" element={<MedicationForm key="edit" />} />
            <Route path="*" element={<Navigate to="/" replace />} />
          </Route>
        ) : (
          <>
            <Route path="/logowanie" element={<Login />} />
            <Route path="/rejestracja" element={<Signup />} />
            <Route path="*" element={<Navigate to="/logowanie" replace />} />
          </>
        )}
      </Routes>
    </BrowserRouter>
  )
}
