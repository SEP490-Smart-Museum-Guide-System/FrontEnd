import React, { useState } from 'react';
import { ArrowRight, Landmark, MapPinned, Loader2, ShieldCheck, UserCheck, Sparkles } from 'lucide-react';
import { useApp } from '../../context/AppContext';
import { requestAccountEmail } from '../../services/auth';

export default function LoginScreen() {
  const { login } = useApp();
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [error, setError] = useState('');
  const [loading, setLoading] = useState(false);
  const [emailAction, setEmailAction] = useState(null);
  const recover = emailAction !== null;
  const [notice, setNotice] = useState('');
  const [codeSent, setCodeSent] = useState(false);

  const submit = async (event) => {
    event.preventDefault();
    if (loading) return;
    setError('');
    setLoading(true);
    try {
      if (recover) {
        const address = email.trim();
        if (codeSent) {
          const fields = new FormData(event.currentTarget);
          const reset = emailAction === 'forgot-password';
          setNotice(await requestAccountEmail(reset ? 'reset-password' : 'verify-email', {
            email: address,
            code: fields.get('code'),
            ...(reset ? { newPassword: fields.get('newPassword') } : {}),
          }));
          setEmailAction(null);
          setCodeSent(false);
        } else {
          setNotice(await requestAccountEmail(emailAction, { email: address }));
          setCodeSent(true);
        }
        return;
      }
      const result = await login(email.trim(), password);
      if (!result?.success) setError(result?.error || 'Email hoặc mật khẩu chưa đúng.');
    } catch (failure) {
      setError(failure.message);
    } finally {
      setLoading(false);
    }
  };

  return (
    <main className="login-page">
      <section className="login-hero">
        <div className="login-seal"><Landmark size={28} /></div>
        <p className="login-eyebrow">SMGS · DI SẢN VIỆT</p>
        <h1>Cổng nghiệp vụ<br />bảo tàng thông minh.</h1>
        <p>Dành cho quản trị viên, nhân viên bảo tàng, nhân viên hệ thống và giám tuyển.</p>
        <div className="login-feature"><MapPinned size={19} />
          <span>Khách tham quan sử dụng ứng dụng Visitor để khám phá và tìm đường đến bảo tàng.</span>
        </div>
      </section>
      <section className="login-panel">
        <div>
          <span className="login-eyebrow login-eyebrow-dark">ĐĂNG NHẬP HỆ THỐNG</span>
          <h2>Chào bạn trở lại</h2>
          <p>Đăng nhập bằng tài khoản đã được cấp.</p>
        </div>

        <form onSubmit={submit} className="login-form">
          <label>
            Email
            <input
              className="form-input"
              type="email"
              autoComplete="username"
              value={email}
              readOnly={codeSent}
              onChange={event => setEmail(event.target.value)}
              placeholder="name@smgs.vn"
              required
              maxLength={256}
              disabled={loading}
            />
          </label>
          {!recover && <label>
            Mật khẩu
            <input
              className="form-input"
              type="password"
              autoComplete="current-password"
              value={password}
              onChange={event => setPassword(event.target.value)}
              placeholder="Nhập mật khẩu"
              required
              maxLength={1024}
              disabled={loading}
            />
          </label>}
          {codeSent && <label>Mã xác nhận
            <input name="code" className="form-input" inputMode="numeric" autoComplete="one-time-code"
              pattern="[0-9]{6}" maxLength={6} required />
          </label>}
          {codeSent && emailAction === 'forgot-password' && <label>Mật khẩu mới
            <input name="newPassword" className="form-input" type="password" autoComplete="new-password"
              minLength={6} maxLength={1024} required />
          </label>}
          {notice && <p role="status">{notice}</p>}
          {error && <p className="login-error" role="alert">{error}</p>}
          <button className="btn btn-primary login-submit" type="submit" disabled={loading}>
            {recover ? (loading ? 'Đang xử lý…' : codeSent ? 'Xác nhận mã' : 'Gửi mã qua email') : loading ? <><Loader2 size={17} className="animate-spin" /> Đang xác thực…</> : <>Đăng nhập <ArrowRight size={17} /></>}
          </button>
        </form>
        <button type="button" className="btn btn-secondary" disabled={loading} onClick={() => {
          setCodeSent(false);
          setEmailAction(recover ? null : 'forgot-password');
          setError('');
          setNotice('');
          setPassword('');
        }}>{recover ? 'Về đăng nhập' : 'Quên mật khẩu?'}</button>
        {codeSent && <button type="button" className="btn btn-secondary" disabled={loading}
          onClick={() => { setCodeSent(false); setError(''); setNotice(''); }}>
          Yêu cầu mã mới
        </button>}
        {!recover && <button type="button" className="btn btn-secondary" disabled={loading} onClick={() => {
          setEmailAction('resend-verification');
          setError('');
          setNotice('');
          setPassword('');
        }}>Gửi lại email xác thực</button>}
        <p><a href="/visitor/">Đăng nhập ứng dụng Khách tham quan</a></p>
        <p><a href="/visitor/?mode=register">Đăng ký tài khoản Khách tham quan</a></p>
      </section>
    </main>
  );
}
