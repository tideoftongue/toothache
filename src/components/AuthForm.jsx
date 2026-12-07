import { useState } from 'react';
import { sendVerificationEmail, signIn, signUp } from '../lib/auth-client.js';

export default function AuthForm({ onAuthed }) {
  const [mode, setMode] = useState('signin');
  const [name, setName] = useState('');
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [error, setError] = useState('');
  const [notice, setNotice] = useState('');
  const [verificationEmail, setVerificationEmail] = useState('');
  const [loading, setLoading] = useState(false);
  const [resending, setResending] = useState(false);

  async function handleSubmit(e) {
    e.preventDefault();
    setError('');
    setNotice('');
    setLoading(true);

    try {
      const result =
        mode === 'signin'
          ? await signIn.email({ email, password })
          : await signUp.email({ name, email, password, callbackURL: window.location.origin });

      if (result.error) {
        setError(result.error.message || 'Something went wrong');
        if (mode === 'signin' && (Number(result.error.status) === 403 || result.error.code === 'EMAIL_NOT_VERIFIED')) {
          setVerificationEmail(email);
          setNotice('Verify your email address before signing in.');
        }
        return;
      }

      if (mode === 'signup') {
        setVerificationEmail(email);
        setMode('signin');
        setNotice('If this address can receive email, a verification link has been sent. Verify it before signing in.');
        return;
      }

      onAuthed();
    } catch {
      setError('Unable to reach the server');
    } finally {
      setLoading(false);
    }
  }

  async function resendVerification() {
    setResending(true);
    setError('');
    try {
      const result = await sendVerificationEmail({
        email: verificationEmail,
        callbackURL: window.location.origin,
      });
      if (result.error) throw new Error(result.error.message || 'Unable to resend verification email');
      setNotice('If this address can receive email, a new verification link has been sent.');
    } catch (requestError) {
      setError(requestError.message || 'Unable to resend verification email');
    } finally {
      setResending(false);
    }
  }

  return (
    <div className="auth-card">
      <h1 className="auth-title">Toothache</h1>
      <p className="auth-subtitle">
        {mode === 'signin' ? 'Sign in to your nation' : 'Create your account'}
      </p>

      <form onSubmit={handleSubmit} className="auth-form">
        {mode === 'signup' && (
          <label className="field">
            <span>Name</span>
            <input
              type="text"
              value={name}
              onChange={(e) => setName(e.target.value)}
              required
              autoComplete="name"
              placeholder="John Doe"
            />
          </label>
        )}

        <label className="field">
          <span>Email</span>
          <input
            type="email"
            value={email}
            onChange={(e) => setEmail(e.target.value)}
            required
            autoComplete="email"
            placeholder="you@example.com"
          />
        </label>

        <label className="field">
          <span>Password</span>
          <input
            type="password"
            value={password}
            onChange={(e) => setPassword(e.target.value)}
            required
            minLength={8}
            autoComplete={mode === 'signin' ? 'current-password' : 'new-password'}
            placeholder="At least 8 characters"
          />
        </label>

        {error && <p className="auth-error">{error}</p>}
        {notice && <p className="auth-notice">{notice}</p>}

        <button type="submit" disabled={loading} className="auth-button">
          {loading ? 'Please wait…' : mode === 'signin' ? 'Sign in' : 'Sign up'}
        </button>
      </form>

      {verificationEmail && (
        <button type="button" className="auth-toggle" onClick={resendVerification} disabled={resending}>
          {resending ? 'Sending…' : 'Resend verification email'}
        </button>
      )}

      <button
        onClick={() => {
          setMode(mode === 'signin' ? 'signup' : 'signin');
          setError('');
          setNotice('');
        }}
        className="auth-toggle"
      >
        {mode === 'signin'
          ? "Don't have an account? Sign up"
          : 'Already have an account? Sign in'}
      </button>
    </div>
  );
}
