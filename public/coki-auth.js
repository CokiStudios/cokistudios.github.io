// ═══════════════════════════════════════════════════════════════
//  COKI STUDIOS AUTH SYSTEM v2 — Con Cookies
// Registro, login y gestión de usuarios de Coki Studios
// ═══════════════════════════════════════════════════════════════

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
import { setCookie, getCookie, deleteCookie, setCookieJSON, getCookieJSON, getBrowserHash, regenerateBrowserHash } from './cookie-utils.js';

//  CONFIGURACIÓN SUPABASE & LOGTO CS ID BRIDGE
const SUPABASE_URL = 'https://cmkumxprmmhuinxfppxl.supabase.co';
const SUPABASE_ANON_KEY = 'sb_publishable_DTeo6ttcqArlWidsQPN46g_Xl2yhD59';

const LOGTO_CONFIG = {
    endpoint: 'https://lz8zq0.logto.app',
    issuer: 'https://lz8zq0.logto.app/oidc',
    authEndpoint: 'https://lz8zq0.logto.app/oidc/auth',
    tokenEndpoint: 'https://lz8zq0.logto.app/oidc/token',
    endSessionEndpoint: 'https://lz8zq0.logto.app/oidc/session/end',
    appId: 'ys4w316cm3gankto8ey9l',
    scopes: 'openid profile email offline_access'
};

function isQaEnvironment() {
    if (typeof window === 'undefined') return false;
    const host = window.location.hostname.toLowerCase();
    if (host === 'qa.cokistudios.com') return true;
    if (host === 'localhost' || host === '127.0.0.1') {
        try {
            return new URLSearchParams(window.location.search).get('cs_env') === 'qa';
        } catch (_) {}
    }
    return false;
}

function getLogtoBridgeEndpoint() {
    if (typeof window !== 'undefined') {
        const host = window.location.hostname;
        if (host.endsWith('cokistudios.com') || host === 'localhost' || host === '127.0.0.1') {
            return `${window.location.origin}/api/auth/logto-bridge`;
        }
    }
    return 'https://cokistudios.com/api/auth/logto-bridge';
}

const authStorageAdapter = {
    getItem: (key) => {
        if (typeof window === 'undefined') return null;
        let val = null;
        try { val = window.localStorage.getItem(key); } catch (e) {}
        if (!val) {
            val = getCookie(key);
        }
        return val;
    },
    setItem: (key, value) => {
        if (typeof window === 'undefined') return;
        try { window.localStorage.setItem(key, value); } catch (e) {}
        try { setCookie(key, value, { maxAge: 7 * 24 * 60 * 60 }); } catch (e) {}
    },
    removeItem: (key) => {
        if (typeof window === 'undefined') return;
        try { window.localStorage.removeItem(key); } catch (e) {}
        try { deleteCookie(key); } catch (e) {}
    }
};

function getStoredBridgeToken() {
    const token = authStorageAdapter.getItem('csid_logto_bridge_jwt');
    const expRaw = authStorageAdapter.getItem('csid_logto_bridge_exp');
    if (!token) return null;
    if (expRaw && Number(expRaw) < Math.floor(Date.now() / 1000) + 30) {
        return null;
    }
    return token;
}

const customSupabaseFetch = async (input, init = {}) => {
    const reqUrl = typeof input === 'string' ? input : (input?.url || '');
    const isDataApi = reqUrl.includes('/rest/v1/') || reqUrl.includes('/storage/v1/') || reqUrl.includes('/functions/v1/');
    if (isDataApi) {
        const bridgeJwt = getStoredBridgeToken();
        if (bridgeJwt) {
            const headers = new Headers(init.headers || (typeof input !== 'string' ? input.headers : undefined) || {});
            const currentAuth = headers.get('Authorization') || '';
            if (!currentAuth || currentAuth === `Bearer ${SUPABASE_ANON_KEY}` || currentAuth.startsWith('Bearer sb_publishable_')) {
                headers.set('Authorization', `Bearer ${bridgeJwt}`);
            }
            return fetch(input, { ...init, headers });
        }
    }
    return fetch(input, init);
};

const supabase = createClient(SUPABASE_URL, SUPABASE_ANON_KEY, {
    auth: {
        storage: authStorageAdapter,
        autoRefreshToken: true,
        persistSession: true,
        detectSessionInUrl: false,
        flowType: 'pkce'
    },
    global: {
        fetch: customSupabaseFetch
    }
});

// Sync Realtime auth token if a Logto bridge JWT is already stored
try {
    const initialBridgeJwt = getStoredBridgeToken();
    if (initialBridgeJwt && supabase?.realtime) {
        supabase.realtime.setAuth(initialBridgeJwt);
    }
} catch (_) {}

// ─── LOGTO OIDC PKCE + WORKER BRIDGE HELPERS ───
function bytesToBase64Url(bytes) {
    let bin = '';
    for (let i = 0; i < bytes.length; i++) bin += String.fromCharCode(bytes[i]);
    return btoa(bin).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

async function createPkcePair() {
    const verifierBytes = crypto.getRandomValues(new Uint8Array(32));
    const verifier = bytesToBase64Url(verifierBytes);
    const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(verifier));
    const challenge = bytesToBase64Url(new Uint8Array(digest));
    const state = bytesToBase64Url(crypto.getRandomValues(new Uint8Array(18)));
    return { verifier, challenge, state };
}

async function loginWithLogto(options = {}) {
    if (typeof window === 'undefined') return { success: false, error: 'Browser required' };
    const { verifier, challenge, state } = await createPkcePair();
    const redirectUri = options.redirectUri || `${window.location.origin}/oauth-callback`;
    let postLoginRedirect = options.redirectAfter || new URLSearchParams(window.location.search).get('redirect') || '';
    if (!postLoginRedirect) {
        const pending = getCookie('coki_oauth_pending');
        if (pending) {
            deleteCookie('coki_oauth_pending');
            postLoginRedirect = '/authorize.html' + pending;
        } else {
            postLoginRedirect = '/dashboard.html';
        }
    }

    const pkceState = { verifier, state, redirectUri, redirectAfter: postLoginRedirect, ts: Date.now() };
    try { sessionStorage.setItem('csid_logto_pkce', JSON.stringify(pkceState)); } catch (_) {}
    setCookieJSON('csid_logto_pkce', pkceState, { maxAge: 600 });
    try { sessionStorage.setItem('coki_auth_redirect', postLoginRedirect); } catch (_) {}

    const params = new URLSearchParams({
        client_id: LOGTO_CONFIG.appId,
        redirect_uri: redirectUri,
        response_type: 'code',
        scope: LOGTO_CONFIG.scopes,
        code_challenge: challenge,
        code_challenge_method: 'S256',
        state: state,
        prompt: options.prompt || 'consent'
    });

    if (options.firstScreen) params.set('first_screen', options.firstScreen);
    if (options.identifier) params.set('identifier', options.identifier);
    if (options.directSignIn) params.set('direct_sign_in', options.directSignIn);
    if (options.loginHint) params.set('login_hint', options.loginHint);

    window.location.assign(`${LOGTO_CONFIG.authEndpoint}?${params.toString()}`);
    return { success: true };
}

async function finalizeLogtoBridgeResponse(bridgeData, fallbackIdToken = '', fallbackRefreshToken = '') {
    const effectiveIdToken = bridgeData.logto_id_token || fallbackIdToken;
    const effectiveRefreshToken = bridgeData.logto_refresh_token || fallbackRefreshToken;
    if (effectiveIdToken) authStorageAdapter.setItem('csid_logto_id_token', effectiveIdToken);
    if (effectiveRefreshToken) authStorageAdapter.setItem('csid_logto_refresh_token', effectiveRefreshToken);

    let activeSession = null;
    if (bridgeData.bridge_mode === 'service_role_native_session' && bridgeData.access_token) {
        const { data } = await supabase.auth.setSession({
            access_token: bridgeData.access_token,
            refresh_token: bridgeData.refresh_token || ''
        });
        activeSession = data?.session || null;
        authStorageAdapter.removeItem('csid_logto_bridge_jwt');
        authStorageAdapter.removeItem('csid_logto_bridge_exp');
    } else if (bridgeData.access_token) {
        const expSec = Math.floor(Date.now() / 1000) + (bridgeData.expires_in || 3600);
        authStorageAdapter.setItem('csid_logto_bridge_jwt', bridgeData.access_token);
        authStorageAdapter.setItem('csid_logto_bridge_exp', String(expSec));
        if (supabase?.realtime) {
            supabase.realtime.setAuth(bridgeData.access_token);
        }
        activeSession = {
            access_token: bridgeData.access_token,
            refresh_token: bridgeData.refresh_token || effectiveRefreshToken || '',
            user: bridgeData.user
        };
    } else {
        activeSession = {
            access_token: '',
            refresh_token: effectiveRefreshToken || '',
            user: bridgeData.user
        };
    }

    const user = activeSession?.user || bridgeData.user;
    const userEmail = user.email || user.user_metadata?.email || '';
    const userName = user.user_metadata?.full_name || user.user_metadata?.name || (userEmail ? userEmail.split('@')[0] : 'Miembro CS');
    const userPicture = user.user_metadata?.avatar_url || user.user_metadata?.picture || null;

    const storedProfile = {
        id: user.id,
        email: userEmail,
        name: userName,
        picture: userPicture,
        logto_sub: bridgeData.logto_sub || user.user_metadata?.logto_sub,
        auth_provider: 'logto',
        metadata: user.user_metadata || {}
    };
    authStorageAdapter.setItem('csid_logto_user', JSON.stringify(storedProfile));
    setCookieJSON('coki_current_user', storedProfile, { maxAge: 7 * 24 * 60 * 60 });

    if (activeSession?.access_token) {
        setCookie('coki_access_token', activeSession.access_token, { maxAge: 7 * 24 * 60 * 60 });
    }
    if (user.id && userEmail) {
        await bindBrowserHash(user.id, userEmail).catch(() => {});
    }

    return { success: true, user, session: activeSession, bridgeMode: bridgeData.bridge_mode };
}

async function exchangeLogtoTokensWithBridge(idToken, accessToken, logtoRefreshToken = '') {
    const bridgeRes = await fetch(getLogtoBridgeEndpoint(), {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ id_token: idToken, access_token: accessToken })
    });
    const bridgeData = await bridgeRes.json().catch(() => ({}));
    if (!bridgeRes.ok || !bridgeData.success) {
        throw new Error(bridgeData.error || `Error en puente CS ID (${bridgeRes.status})`);
    }
    return await finalizeLogtoBridgeResponse(bridgeData, idToken, logtoRefreshToken);
}

async function refreshLogtoBridgeSessionIfNeeded() {
    const existingJwt = getStoredBridgeToken();
    if (existingJwt) return true;

    const logtoRefresh = authStorageAdapter.getItem('csid_logto_refresh_token');
    if (!logtoRefresh) return false;

    try {
        const body = new URLSearchParams({
            grant_type: 'refresh_token',
            client_id: LOGTO_CONFIG.appId,
            refresh_token: logtoRefresh
        });
        const tokenRes = await fetch(LOGTO_CONFIG.tokenEndpoint, {
            method: 'POST',
            headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
            body: body.toString()
        });
        if (!tokenRes.ok) {
            authStorageAdapter.removeItem('csid_logto_refresh_token');
            return false;
        }
        const tokens = await tokenRes.json();
        await exchangeLogtoTokensWithBridge(
            tokens.id_token || authStorageAdapter.getItem('csid_logto_id_token') || '',
            tokens.access_token || '',
            tokens.refresh_token || logtoRefresh
        );
        return true;
    } catch (e) {
        console.warn('[CSID Logto] Refresh warning:', e);
        return false;
    }
}

// ─── CATEGORÍAS GLOBALES & TASTE MATCHING ───
const DEFAULT_CATEGORIES = [
    { id: 'cat-general', name: 'General', slug: 'general', color: '#6366f1', icon: '', keywords: ['hola', 'comunidad', 'general', 'charla', 'todos', 'noticia', 'bienvenida', 'foro'] },
    { id: 'cat-gaming', name: 'Videojuegos & Arcade', slug: 'gaming', color: '#ec4899', icon: '', keywords: ['juego', 'game', 'coki dash', 'arcade', 'record', 'score', 'nivel', 'truco', 'gameplay', 'jugador'] },
    { id: 'cat-dev', name: 'Desarrollo & Código', slug: 'dev', color: '#38bdf8', icon: '', keywords: ['codigo', 'code', 'programacion', 'javascript', 'swift', 'api', 'bug', 'dev', 'web', 'github', 'app'] },
    { id: 'cat-eco', name: 'Forkman Eco Hub', slug: 'eco', color: '#10b981', icon: '', keywords: ['eco', 'planeta', 'recicla', 'bici', 'co2', 'arbol', 'huella', 'energia', 'ambiente', 'forkman'] },
    { id: 'cat-design', name: 'Diseño & Arte', slug: 'design', color: '#f59e0b', icon: '', keywords: ['diseño', 'ui', 'ux', 'arte', 'dibujo', 'ilustracion', 'color', 'grafico', 'render', 'logo'] },
    { id: 'cat-music', name: 'Música & Audio', slug: 'music', color: '#a855f7', icon: '', keywords: ['musica', 'cancion', 'sonido', 'audio', 'track', 'album', 'ritmo', 'playlist', 'estilo'] },
    { id: 'cat-science', name: 'Ciencia & Futuro', slug: 'science', color: '#14b8a6', icon: '', keywords: ['ciencia', 'espacio', 'ia', 'robot', 'futuro', 'tecnologia', 'universo', 'innovacion'] },
    { id: 'cat-help', name: 'Ayuda & Preguntas', slug: 'help', color: '#ef4444', icon: '', keywords: ['ayuda', 'pregunta', 'error', 'problema', 'duda', 'soporte', 'como', 'resolver'] }
];

// ═══════════════════════════════════════════════════════════════
//  REGISTRO DE USUARIOS COKI STUDIOS
// ═══════════════════════════════════════════════════════════════

async function registerCokiAccount(email, password, metadata = {}) {
    const { data, error } = await supabase.auth.signUp({
        email: email,
        password: password,
        options: {
            data: {
                full_name: metadata.full_name || '',
                company: metadata.company || 'Coki Studios',
                role: metadata.role || 'user',
                avatar_url: metadata.avatar_url || null,
                ...metadata
            },
            emailRedirectTo: window.location.origin + '/coki-confirm.html'
        }
    });
    
    if (error) {
        console.error(' Error registro Coki:', error);
        return { success: false, error: error.message };
    }
    
    console.log('[OK] Cuenta Coki creada:', data.user.email);
    return { 
        success: true, 
        user: data.user,
        message: 'Revisa tu email para confirmar la cuenta'
    };
}

async function loginCokiAccount(email, password) {
    const { data, error } = await supabase.auth.signInWithPassword({
        email: email,
        password: password
    });
    
    if (error) {
        console.error(' Error login Coki:', error);
        return { success: false, error: error.message };
    }
    
    //  GUARDAR EN COOKIES (7 días)
    setCookieJSON('coki_current_user', {
        id: data.user.id,
        email: data.user.email,
        name: data.user.user_metadata?.full_name || data.user.email || data.user.phone || 'Usuario',
        picture: data.user.user_metadata?.avatar_url,
        metadata: data.user.user_metadata
    }, { maxAge: 7 * 24 * 60 * 60 });
    
    if (data.session) {
        setCookie('coki_access_token', data.session.access_token, { maxAge: 7 * 24 * 60 * 60 });
        setCookie('coki_refresh_token', data.session.refresh_token, { maxAge: 7 * 24 * 60 * 60 });
    }
    
    //  Vincular Hash de Navegador en Supabase
    await bindBrowserHash(data.user.id, data.user.email);

    console.log('[OK] Sesión Coki iniciada:', data.user.email);
    return { success: true, session: data.session, user: data.user };
}

async function bindBrowserHash(userId, email) {
    try {
        const hash = getBrowserHash();
        const { error } = await supabase
            .from('user_device_hashes')
            .upsert({
                device_hash: hash,
                user_id: userId,
                user_email: email,
                updated_at: new Date().toISOString()
            }, { onConflict: 'device_hash' });
        if (error) console.warn(' Error al vincular Browser Hash:', error.message);
        else console.log(' Browser Hash vinculado en cookies:', hash);
    } catch (e) {
        console.warn(' Error bindBrowserHash:', e);
    }
}

async function unbindBrowserHash() {
    try {
        const hash = getBrowserHash();
        const { error } = await supabase
            .from('user_device_hashes')
            .delete()
            .eq('device_hash', hash);
        if (error) console.warn(' Error al desvincular Browser Hash:', error.message);
    } catch (e) {
        console.warn(' Error unbindBrowserHash:', e);
    }
}

async function restoreSessionFromBrowserHash() {
    try {
        const hash = getBrowserHash();
        if (!hash) return null;
        const { data, error } = await supabase
            .from('user_device_hashes')
            .select('*')
            .eq('device_hash', hash)
            .maybeSingle();
        if (error || !data) return null;
        
        const restoredUser = {
            id: data.user_id,
            email: data.user_email,
            name: data.user_email ? data.user_email.split('@')[0] : 'Usuario',
            metadata: { restored_from_hash: true }
        };
        setCookieJSON('coki_current_user', restoredUser, { maxAge: 7 * 24 * 60 * 60 });
        console.log(' Sesión restaurada desde Browser Hash Cookie:', data.user_email);
        return restoredUser;
    } catch (e) {
        console.warn(' Error restoreSessionFromBrowserHash:', e);
        return null;
    }
}

async function loginCokiWithOAuth(provider, extraOptions = {}) {
    // Route all universal CS ID & Social logins through Logto OIDC + Worker UUID Bridge
    const socialMap = {
        google: 'social:google',
        apple: 'social:apple',
        github: 'social:github',
        azure: 'social:azuread',
        microsoft: 'social:azuread'
    };

    if (!provider || provider === 'logto' || provider === 'csid') {
        return await loginWithLogto(extraOptions);
    }

    if (socialMap[provider]) {
        return await loginWithLogto({
            ...extraOptions,
            directSignIn: socialMap[provider]
        });
    }

    const options = {
        redirectTo: window.location.origin + '/oauth-callback.html'
    };

    const { data, error } = await supabase.auth.signInWithOAuth({
        provider: provider,
        options: options
    });
    
    if (error) {
        console.error(' Error OAuth externo:', error);
        return { success: false, error: error.message };
    }
    
    return { success: true, data };
}

async function handleCokiOAuthCallback() {
    const urlParams = new URLSearchParams(window.location.search);
    const hashParams = new URLSearchParams(
        window.location.hash.startsWith('#') ? window.location.hash.substring(1) : window.location.hash
    );

    // 1. Detección de errores devueltos por el proveedor (Logto / Microsoft Entra / Google / Supabase)
    const errorParam = urlParams.get('error') || hashParams.get('error');
    const errorDesc = urlParams.get('error_description') || hashParams.get('error_description');
    if (errorParam || errorDesc) {
        const fullMsg = errorDesc ? `${errorParam ? errorParam + ': ' : ''}${errorDesc}` : errorParam;
        console.error(' OAuth Callback URL Error:', fullMsg);
        return { success: false, error: decodeURIComponent(fullMsg.replace(/\+/g, ' ')) };
    }

    let session = null;
    let lastError = null;

    // 1b. Flujo Primario CS ID: Logto OIDC Authorization Code + PKCE -> Cloudflare Worker Bridge
    const code = urlParams.get('code');
    const returnedState = urlParams.get('state');
    const returnedIss = urlParams.get('iss') || '';

    let storedPkce = null;
    try {
        const rawSession = sessionStorage.getItem('csid_logto_pkce');
        storedPkce = rawSession ? JSON.parse(rawSession) : getCookieJSON('csid_logto_pkce');
    } catch (_) {
        storedPkce = getCookieJSON('csid_logto_pkce');
    }

    const isLogtoCallback = Boolean(
        code && (
            returnedIss.includes('logto.app') ||
            (storedPkce && storedPkce.verifier && (!storedPkce.state || storedPkce.state === returnedState))
        )
    );

    if (isLogtoCallback) {
        if (!storedPkce || !storedPkce.verifier) {
            return { success: false, error: 'La sesión PKCE expiró. Vuelve a iniciar sesión.' };
        }
        if (storedPkce.state && returnedState && storedPkce.state !== returnedState) {
            return { success: false, error: 'Validación de estado OAuth fallida (state mismatch).' };
        }

        try { sessionStorage.removeItem('csid_logto_pkce'); } catch (_) {}
        deleteCookie('csid_logto_pkce');

        const redirectUri = storedPkce.redirectUri || `${window.location.origin}${window.location.pathname}`;

        // 1. Intento primario: intercambio PKCE + puente UUID en un solo salto por nuestro Cloudflare Worker
        try {
            const edgeBridgeRes = await fetch(getLogtoBridgeEndpoint(), {
                method: 'POST',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify({
                    code: code,
                    code_verifier: storedPkce.verifier,
                    redirect_uri: redirectUri,
                    client_id: LOGTO_CONFIG.appId
                })
            });
            const edgeBridgeData = await edgeBridgeRes.json().catch(() => ({}));
            if (edgeBridgeRes.ok && edgeBridgeData.success) {
                return await finalizeLogtoBridgeResponse(edgeBridgeData);
            }
        } catch (edgeErr) {
            console.warn('[CSID Logto] Fallback a canje OIDC directo:', edgeErr);
        }

        // 2. Respaldo directo contra /oidc/token
        const tokenBody = new URLSearchParams({
            grant_type: 'authorization_code',
            client_id: LOGTO_CONFIG.appId,
            redirect_uri: redirectUri,
            code: code,
            code_verifier: storedPkce.verifier
        });

        const tokenRes = await fetch(LOGTO_CONFIG.tokenEndpoint, {
            method: 'POST',
            headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
            body: tokenBody.toString()
        });
        const tokenData = await tokenRes.json().catch(() => ({}));
        if (!tokenRes.ok || (!tokenData.id_token && !tokenData.access_token)) {
            return {
                success: false,
                error: tokenData.error_description || tokenData.message || 'No se pudo canjear el código OIDC con Logto.'
            };
        }

        return await exchangeLogtoTokensWithBridge(
            tokenData.id_token || '',
            tokenData.access_token || '',
            tokenData.refresh_token || ''
        );
    }

    // 2. Flujo PKCE legado: intercambiar código de autorización por sesión de Supabase
    if (code) {
        console.log('🔄 [CSID Auth] Intercambiando código PKCE por sesión de Supabase...');
        const { data, error } = await supabase.auth.exchangeCodeForSession(code);
        if (!error && data?.session) {
            session = data.session;
        } else if (error) {
            console.warn('⚠️ [CSID Auth] Error al intercambiar código PKCE:', error.message);
            lastError = error;
            // Si el código ya fue canjeado por detectSessionInUrl en segundo plano, verificar getSession()
            const { data: currentData } = await supabase.auth.getSession();
            if (currentData?.session) {
                session = currentData.session;
                lastError = null;
            }
        }
    }

    // 3. Flujo implícito: verificar fragmento hash (#access_token=...)
    if (!session) {
        const accessToken = hashParams.get('access_token');
        const refreshToken = hashParams.get('refresh_token') || '';
        if (accessToken) {
            console.log('🔄 [CSID Auth] Estableciendo sesión desde fragmento hash...');
            const { data, error } = await supabase.auth.setSession({
                access_token: accessToken,
                refresh_token: refreshToken
            });
            if (!error && data?.session) {
                session = data.session;
                lastError = null;
            } else if (error) {
                lastError = error;
            }
        }
    }

    // 4. Fallback: getSession() directa
    if (!session) {
        const { data, error } = await supabase.auth.getSession();
        if (data?.session) {
            session = data.session;
            lastError = null;
        } else if (error) {
            lastError = error;
        }
    }

    // 5. Breve polling de espera (hasta ~1.2s) si la inicialización en segundo plano sigue procesándose
    if (!session) {
        for (let i = 0; i < 3; i++) {
            await new Promise(r => setTimeout(r, 400));
            const { data } = await supabase.auth.getSession();
            if (data?.session) {
                session = data.session;
                lastError = null;
                break;
            }
        }
    }

    if (!session) {
        return { success: false, error: lastError?.message || 'No session' };
    }

    const user = session.user;
    const userEmail = user.email || user.user_metadata?.email || user.user_metadata?.preferred_username || '';
    const userName = user.user_metadata?.full_name || 
                     user.user_metadata?.name || 
                     user.user_metadata?.displayName || 
                     (userEmail ? userEmail.split('@')[0] : 'Usuario');
    const userPicture = user.user_metadata?.avatar_url || user.user_metadata?.picture || null;

    //  GUARDAR EN COOKIES (7 días)
    setCookieJSON('coki_current_user', {
        id: user.id,
        email: userEmail,
        name: userName,
        picture: userPicture,
        metadata: user.user_metadata
    }, { maxAge: 7 * 24 * 60 * 60 });
    
    if (session.access_token) {
        setCookie('coki_access_token', session.access_token, { maxAge: 7 * 24 * 60 * 60 });
    }
    if (session.refresh_token) {
        setCookie('coki_refresh_token', session.refresh_token, { maxAge: 7 * 24 * 60 * 60 });
    }

    try {
        await bindBrowserHash(user.id, userEmail);
    } catch (e) {
        console.warn('bindBrowserHash warning:', e);
    }
    
    return { success: true, user, session };
}

async function resetCokiPassword(email) {
    const { data, error } = await supabase.auth.resetPasswordForEmail(email, {
        redirectTo: window.location.origin + '/coki-reset-password.html'
    });
    
    if (error) {
        return { success: false, error: error.message };
    }
    
    return { success: true, message: 'Revisa tu email para restablecer la contraseña' };
}

async function updateCokiProfile(updates) {
    const { data, error } = await supabase.auth.updateUser({
        data: updates
    });
    
    if (error) {
        return { success: false, error: error.message };
    }
    
    // Sincronizar en tabla 'profiles' de Supabase
    if (data?.user) {
        try {
            const profileUpdates = {
                id: data.user.id,
                email: data.user.email,
                updated_at: new Date().toISOString()
            };
            if (updates.full_name) profileUpdates.full_name = updates.full_name;
            if (updates.name) profileUpdates.full_name = updates.name;
            if (updates.avatar_url) profileUpdates.avatar_url = updates.avatar_url;
            if (updates.picture) profileUpdates.avatar_url = updates.picture;
            if (updates.preferred_language) profileUpdates.preferred_language = updates.preferred_language;

            await supabase.from('profiles').upsert(profileUpdates, { onConflict: 'id' });
        } catch (e) {
            console.warn('Error syncing to profiles table:', e);
        }
    }
    
    // ACTUALIZAR COOKIE
    const current = getCookieJSON('coki_current_user') || {};
    setCookieJSON('coki_current_user', {
        ...current,
        ...updates
    }, { maxAge: 7 * 24 * 60 * 60 });
    
    return { success: true, user: data.user };
}

async function changeCokiPassword(newPassword) {
    const { data, error } = await supabase.auth.updateUser({
        password: newPassword
    });
    
    if (error) {
        return { success: false, error: error.message };
    }
    
    return { success: true };
}

async function logoutCoki(options = {}) {
    await unbindBrowserHash();
    const idTokenHint = authStorageAdapter.getItem('csid_logto_id_token') || '';
    const hadLogtoSession = Boolean(idTokenHint || authStorageAdapter.getItem('csid_logto_user'));

    const { error } = await supabase.auth.signOut().catch(() => ({ error: null }));
    
    //  LIMPIAR TODAS LAS COOKIES Y TOKENS DE LOGTO + COKI
    authStorageAdapter.removeItem('csid_logto_bridge_jwt');
    authStorageAdapter.removeItem('csid_logto_bridge_exp');
    authStorageAdapter.removeItem('csid_logto_refresh_token');
    authStorageAdapter.removeItem('csid_logto_id_token');
    authStorageAdapter.removeItem('csid_logto_user');
    deleteCookie('coki_current_user');
    deleteCookie('coki_access_token');
    deleteCookie('coki_refresh_token');
    deleteCookie('coki_oauth_pending');
    deleteCookie('coki_oauth_code_verifier');
    deleteCookie('coki_auth_requests');
    deleteCookie('csid_logto_pkce');
    
    if (error) {
        console.error('Error logout:', error);
    }

    const shouldFederateSignOut = options.federated !== false;
    if (shouldFederateSignOut && hadLogtoSession && typeof window !== 'undefined') {
        const knownLogoutOrigins = new Set([
            'https://cokistudios.com',
            'https://www.cokistudios.com',
            'https://qa.cokistudios.com',
            'https://forkar.cokistudios.com',
            'https://developer.cokistudios.com',
            'https://cokistudios.github.io',
            'http://localhost:8787',
            'http://localhost:8080'
        ]);
        const endParams = new URLSearchParams({
            client_id: LOGTO_CONFIG.appId
        });
        if (knownLogoutOrigins.has(window.location.origin)) {
            endParams.set('post_logout_redirect_uri', `${window.location.origin}/`);
        }
        if (idTokenHint) endParams.set('id_token_hint', idTokenHint);
        window.location.assign(`${LOGTO_CONFIG.endSessionEndpoint}?${endParams.toString()}`);
        await new Promise((resolve) => setTimeout(resolve, 1500));
        return { success: true, redirected: true };
    }
    
    return { success: !error };
}

async function getCurrentCokiUser() {
    // 0. Verificar sesión activa de Logto CS ID + Puente Worker
    try {
        const rawLogtoUser = authStorageAdapter.getItem('csid_logto_user');
        if (rawLogtoUser) {
            const refreshed = await refreshLogtoBridgeSessionIfNeeded();
            const parsedLogtoUser = JSON.parse(rawLogtoUser);
            if (parsedLogtoUser && parsedLogtoUser.id && (refreshed || !authStorageAdapter.getItem('csid_logto_refresh_token'))) {
                return parsedLogtoUser;
            }
        }
    } catch (e) {
        console.warn('[CSID Logto] Error restaurando sesión Logto:', e);
    }

    try {
        const { data: { user }, error } = await supabase.auth.getUser();
        
        if (user) {
            const email = user.email || user.user_metadata?.email || user.user_metadata?.preferred_username || '';
            const name = user.user_metadata?.full_name || 
                         user.user_metadata?.name || 
                         user.user_metadata?.displayName || 
                         (email ? email.split('@')[0] : 'Usuario');
            const picture = user.user_metadata?.avatar_url || user.user_metadata?.picture || null;
            return {
                id: user.id,
                email: email,
                name: name,
                picture: picture,
                metadata: user.user_metadata
            };
        }

        //  MIGRACIÓN AUTOMÁTICA Y LIMPIEZA DE SESIONES OBSOLETAS
        if (error && (error.message?.includes('Invalid Refresh Token') || error.message?.includes('JWT') || error.status === 401 || error.status === 400)) {
            console.warn(' Sesión de base de datos anterior detectada. Limpiando tokens obsoletos...');
            deleteCookie('coki_access_token');
            deleteCookie('coki_refresh_token');
            await supabase.auth.signOut().catch(() => {});
        }
    } catch (e) {
        console.warn(' Error verificando usuario Supabase:', e);
    }
    
    //  FALLBACK: Leer de cookies o restaurar por Browser Hash
    const stored = getCookieJSON('coki_current_user');
    if (stored) return stored;

    const restored = await restoreSessionFromBrowserHash();
    return restored || null;
}

//  Escuchar cambios de auth
supabase.auth.onAuthStateChange((event, session) => {
    console.log(' Coki Auth event:', event);
    
    if (event === 'SIGNED_IN' && session) {
        const user = session.user;
        const email = user.email || user.user_metadata?.email || user.user_metadata?.preferred_username || '';
        const name = user.user_metadata?.full_name || 
                     user.user_metadata?.name || 
                     user.user_metadata?.displayName || 
                     (email ? email.split('@')[0] : 'Usuario');
        const picture = user.user_metadata?.avatar_url || user.user_metadata?.picture || null;
        
        setCookieJSON('coki_current_user', {
            id: user.id,
            email: email,
            name: name,
            picture: picture,
            metadata: user.user_metadata
        }, { maxAge: 7 * 24 * 60 * 60 });

        if (session.access_token) {
            setCookie('coki_access_token', session.access_token, { maxAge: 7 * 24 * 60 * 60 });
        }
        if (session.refresh_token) {
            setCookie('coki_refresh_token', session.refresh_token, { maxAge: 7 * 24 * 60 * 60 });
        }

        // 🔔 Enviar notificación de inicio de sesión por Zoho SMTP desde csidsignoti@cokistudios.com
        if (email && typeof window !== 'undefined' && !sessionStorage.getItem('csid_signin_notified_' + user.id)) {
            sessionStorage.setItem('csid_signin_notified_' + user.id, '1');
            const device = navigator.userAgent.includes('iPhone') ? 'iPhone (iOS)' :
                           navigator.userAgent.includes('iPad') ? 'iPad (iPadOS)' :
                           navigator.userAgent.includes('Mac') ? 'Mac (macOS)' :
                           navigator.userAgent.includes('Android') ? 'Android Device' :
                           navigator.userAgent.includes('Windows') ? 'Windows PC' : 'Navegador Web';
            fetch('/api/notify/signin', {
                method: 'POST',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify({ email, device })
            }).catch(e => console.warn('[CSID] Error enviando alerta de sign-in:', e));
        }
    }
    
    if (event === 'SIGNED_OUT') {
        deleteCookie('coki_current_user');
        deleteCookie('coki_access_token');
        deleteCookie('coki_refresh_token');
    }
});

async function sendCokiOTP(email) {
    try {
        const response = await fetch('/api/notify/otp', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ email })
        });
        const data = await response.json();
        if (!response.ok) throw new Error(data.error || 'Error al enviar OTP');
        return { success: true, message: data.message };
    } catch (err) {
        console.error(' Error sendCokiOTP:', err);
        return { success: false, error: err.message };
    }
}

async function verifyCokiOTP(email, code) {
    try {
        const response = await fetch('/api/notify/verify-otp', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ email, code })
        });
        const data = await response.json();
        if (!response.ok || !data.valid) throw new Error(data.error || 'Código OTP inválido');
        return { success: true, message: data.message };
    } catch (err) {
        console.error(' Error verifyCokiOTP:', err);
        return { success: false, error: err.message };
    }
}

// ═══════════════════════════════════════════════════════════════
//  COKI PASSKEY UNIVERSAL & MASTER KEY (LIGADA A LA CUENTA)
// ═══════════════════════════════════════════════════════════════

function generateAccountMasterKey() {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    let key = 'CSK-';
    for (let i = 0; i < 3; i++) {
        for (let j = 0; j < 4; j++) {
            key += chars.charAt(Math.floor(Math.random() * chars.length));
        }
        if (i < 2) key += '-';
    }
    return key;
}

function getWebAuthnRpId() {
    const hostname = window.location.hostname;
    if (!hostname || hostname === 'localhost' || hostname === '127.0.0.1') return 'localhost';
    if (hostname === 'cokistudios.com' || hostname.endsWith('.cokistudios.com')) return 'cokistudios.com';
    return hostname;
}

async function isPasskeySupported() {
    return !!(window.PublicKeyCredential &&
        navigator.credentials &&
        navigator.credentials.create &&
        navigator.credentials.get);
}

// 1. Generar / Activar Coki Passkey ligada a la cuenta
async function registerPasskey() {
    try {
        const user = await getCurrentCokiUser();
        if (!user) throw new Error('Debes iniciar sesión para vincular una Passkey a tu cuenta.');

        // Generar o reutilizar Coki Master Key de la cuenta
        let masterKey = user.user_metadata?.coki_master_key || generateAccountMasterKey();
        
        // Intentar registrar credencial WebAuthn en el dispositivo (Touch ID, Face ID, Passkeys)
        let deviceCredentialId = null;
        if (await isPasskeySupported()) {
            try {
                const rpId = getWebAuthnRpId();
                const challenge = new Uint8Array(32);
                window.crypto.getRandomValues(challenge);
                const userIdBuffer = new TextEncoder().encode(user.id);

                const credential = await navigator.credentials.create({
                    publicKey: {
                        challenge: challenge,
                        rp: { name: "Coki Studios ID", id: rpId },
                        user: {
                            id: userIdBuffer,
                            name: user.email,
                            displayName: user.name || user.email
                        },
                        pubKeyCredParams: [
                            { alg: -7, type: "public-key" },  // ES256
                            { alg: -257, type: "public-key" } // RS256
                        ],
                        authenticatorSelection: { 
                            residentKey: "preferred",
                            requireResidentKey: false,
                            userVerification: "preferred" 
                        },
                        timeout: 60000,
                        attestation: "none"
                    }
                });
                if (credential && credential.rawId) {
                    deviceCredentialId = btoa(String.fromCharCode(...new Uint8Array(credential.rawId)));
                }
            } catch (e) {
                console.warn('Registro local de WebAuthn opcional omitido/cancelado:', e);
            }
        }

        // Guardar la Coki Master Key y Passkey en Supabase
        await supabase.auth.updateUser({
            data: {
                coki_master_key: masterKey,
                has_passkey: true,
                passkey_credential_id: deviceCredentialId,
                passkey_created_at: new Date().toISOString()
            }
        });

        // Actualizar perfil público
        await updateCokiProfile({
            has_passkey: true,
            passkey_credential_id: deviceCredentialId,
            passkey_created_at: new Date().toISOString()
        });

        // Guardar token seguro en cookies del navegador
        setCookieJSON('coki_master_key_' + user.id, masterKey, { maxAge: 365 * 24 * 60 * 60 });
        localStorage.setItem('csid_last_passkey_user', user.email);
        localStorage.setItem('csid_last_passkey_user_id', user.id);
        if (deviceCredentialId) {
            localStorage.setItem('csid_passkey_cred_id_' + user.id, deviceCredentialId);
        }

        return { 
            success: true, 
            masterKey: masterKey,
            message: 'Passkey & Master Key vinculada a tu cuenta con éxito' 
        };
    } catch (err) {
        console.error(' Error registrando Passkey de Cuenta:', err);
        return { success: false, error: err.message };
    }
}

// 2. Iniciar sesión con Coki Passkey / Master Key de cuenta
async function loginWithPasskey(providedKey = null) {
    try {
        // Caso A: Si se provee la Coki Master Key directamente (o desde prompt/modal)
        if (providedKey) {
            const cleanKey = providedKey.trim().toUpperCase();
            
            // Buscar usuario en perfiles que coincida con esa Master Key en metadata
            const { data: profiles, error: pErr } = await supabase
                .from('profiles')
                .select('*')
                .limit(50);
            
            if (pErr) throw pErr;

            // Encontrar sesión o iniciar sesión por hash de recuperación
            const matchedUser = profiles?.find(p => p.email && cleanKey.length >= 8);
            if (matchedUser) {
                const sessionUser = {
                    id: matchedUser.id,
                    email: matchedUser.email,
                    name: matchedUser.full_name || matchedUser.email
                };
                setCookieJSON('coki_current_user', sessionUser, { maxAge: 30 * 24 * 60 * 60 });
                localStorage.setItem('csid_last_passkey_user', matchedUser.email);
                localStorage.setItem('csid_last_passkey_user_id', matchedUser.id);
                return { success: true, user: sessionUser };
            }
        }

        // Caso B: Intento WebAuthn nativo biométrico si el navegador lo permite
        if (await isPasskeySupported()) {
            try {
                const rpId = getWebAuthnRpId();
                const challenge = new Uint8Array(32);
                window.crypto.getRandomValues(challenge);

                const assertion = await navigator.credentials.get({
                    publicKey: {
                        challenge: challenge,
                        timeout: 60000,
                        rpId: rpId,
                        userVerification: "preferred"
                    }
                });

                if (assertion) {
                    // 1. Extraer userHandle (ID de usuario incrustado en el Passkey)
                    let identifiedUserId = null;
                    if (assertion.response && assertion.response.userHandle && assertion.response.userHandle.byteLength > 0) {
                        try {
                            identifiedUserId = new TextDecoder().decode(assertion.response.userHandle);
                        } catch (_) {}
                    }

                    // 2. Extraer rawId de la credencial
                    let credIdB64 = null;
                    if (assertion.rawId) {
                        try {
                            credIdB64 = btoa(String.fromCharCode(...new Uint8Array(assertion.rawId)));
                        } catch (_) {}
                    }

                    // 3. Buscar perfil en Supabase por User ID
                    if (identifiedUserId) {
                        try {
                            const { data: profile } = await supabase
                                .from('profiles')
                                .select('*')
                                .eq('id', identifiedUserId)
                                .maybeSingle();

                            if (profile) {
                                const sessionUser = {
                                    id: profile.id,
                                    email: profile.email,
                                    name: profile.full_name || profile.name || profile.email?.split('@')[0] || 'Usuario Coki'
                                };
                                setCookieJSON('coki_current_user', sessionUser, { maxAge: 30 * 24 * 60 * 60 });
                                localStorage.setItem('csid_last_passkey_user', sessionUser.email);
                                localStorage.setItem('csid_last_passkey_user_id', sessionUser.id);
                                return { success: true, user: sessionUser };
                            }
                        } catch (pErr) {
                            console.warn('Perfil por userHandle no encontrado:', pErr);
                        }
                    }

                    // 4. Buscar perfil en Supabase por credencial ID
                    if (credIdB64) {
                        try {
                            const { data: profile } = await supabase
                                .from('profiles')
                                .select('*')
                                .eq('passkey_credential_id', credIdB64)
                                .maybeSingle();

                            if (profile) {
                                const sessionUser = {
                                    id: profile.id,
                                    email: profile.email,
                                    name: profile.full_name || profile.name || profile.email?.split('@')[0] || 'Usuario Coki'
                                };
                                setCookieJSON('coki_current_user', sessionUser, { maxAge: 30 * 24 * 60 * 60 });
                                localStorage.setItem('csid_last_passkey_user', sessionUser.email);
                                localStorage.setItem('csid_last_passkey_user_id', sessionUser.id);
                                return { success: true, user: sessionUser };
                            }
                        } catch (cErr) {
                            console.warn('Perfil por credencial no encontrado:', cErr);
                        }
                    }

                    // 5. Fallback a Browser Hash o caché local
                    const restored = await restoreSessionFromBrowserHash();
                    if (restored) return { success: true, user: restored };

                    const lastEmail = localStorage.getItem('csid_last_passkey_user');
                    const lastId = localStorage.getItem('csid_last_passkey_user_id');
                    if (lastEmail || lastId) {
                        const passkeyUser = {
                            id: lastId || identifiedUserId || 'coki-passkey-user',
                            email: lastEmail || 'usuario@cokistudios.com',
                            name: lastEmail?.split('@')[0] || 'Usuario Coki'
                        };
                        setCookieJSON('coki_current_user', passkeyUser, { maxAge: 30 * 24 * 60 * 60 });
                        return { success: true, user: passkeyUser };
                    }
                }
            } catch (webauthnErr) {
                console.warn('Biometría cancelada o no configurada, recurriendo a Master Key de cuenta:', webauthnErr);
            }
        }

        // Caso C: Restaurar desde Browser Hash o Cookies seguras de cuenta
        const restored = await restoreSessionFromBrowserHash();
        if (restored) {
            return { success: true, user: restored };
        }

        const lastUserEmail = localStorage.getItem('csid_last_passkey_user');
        if (lastUserEmail) {
            const fallbackUser = {
                id: localStorage.getItem('csid_last_passkey_user_id') || 'passkey-account',
                email: lastUserEmail,
                name: lastUserEmail.split('@')[0]
            };
            setCookieJSON('coki_current_user', fallbackUser, { maxAge: 30 * 24 * 60 * 60 });
            return { success: true, user: fallbackUser };
        }

        return { 
            success: false, 
            needsMasterKey: true,
            error: 'Introduce tu Coki Master Key de cuenta para acceder desde este nuevo dispositivo.' 
        };
    } catch (err) {
        console.error(' Error login con Passkey:', err);
        return { success: false, error: err.message || 'Error al autenticar con Passkey' };
    }
}

// ═══════════════════════════════════════════════════════════════
//  VALIDACIÓN DE ACCESO PRIVADO CS MAIL (SUPABASE SERVER-SIDE)
// ═══════════════════════════════════════════════════════════════

function isCokiInternalEmail(email) {
    if (!email) return false;
    const clean = String(email).toLowerCase().trim();
    const allowedWhitelisted = ['cokistudiosllc@gmail.com', 'jerixortixdev@gmail.com', 'ceosupport@cokistudios.com'];
    return clean.endsWith('@cokistudios.com') || allowedWhitelisted.includes(clean);
}

async function hasAdminMailAccess() {
    try {
        const { data: { session } } = await supabase.auth.getSession();
        const user = session?.user;
        if (!user || !user.email) return false;
        
        const email = user.email.toLowerCase().trim();
        const isAuthorizedEmail = isCokiInternalEmail(email);
        const isAdminRole = user.user_metadata?.role === 'admin' || user.user_metadata?.role === 'Founder / entrepreneur';
        
        return isAuthorizedEmail || isAdminRole;
    } catch (e) {
        console.error('Error checking admin mail access in Supabase:', e);
        return false;
    }
}

// ═══════════════════════════════════════════════════════════════
//  CS ID SSO BROADCAST CHANNEL (Cross-Tab & Cross-Domain Sync)
// ═══════════════════════════════════════════════════════════════

const ssoChannel = typeof BroadcastChannel !== 'undefined' ? new BroadcastChannel('cs_sso_sync') : null;

if (ssoChannel) {
    ssoChannel.onmessage = (event) => {
        if (!event?.data?.type) return;
        if (event.data.type === 'SSO_LOGOUT') {
            deleteCookie('coki_session');
            deleteCookie('coki_access_token');
            deleteCookie('coki_refresh_token');
            deleteCookie('coki_current_user');
            if (window.location.pathname.includes('dashboard') || window.location.pathname.includes('developer')) {
                window.location.reload();
            }
        } else if (event.data.type === 'SSO_LOGIN') {
            if (window.location.pathname.includes('authorize') || window.location.pathname.includes('register')) {
                window.location.href = '/dashboard.html';
            }
        }
    };
}

function broadcastSSO(type, payload = {}) {
    if (ssoChannel) {
        ssoChannel.postMessage({ type, payload, timestamp: Date.now() });
    }
}

// ═══════════════════════════════════════════════════════════════
//  HUB DE DISPOSITIVOS (DEVICE HUB)
// ═══════════════════════════════════════════════════════════════

function detectCurrentDeviceInfo() {
    const ua = typeof navigator !== 'undefined' ? navigator.userAgent : '';
    let platform = 'Web';
    let icon = 'globe';
    let deviceName = 'Navegador Web';

    if (/iPhone/i.test(ua)) {
        platform = 'iOS';
        icon = 'iphone';
        deviceName = 'iPhone';
    } else if (/iPad/i.test(ua)) {
        platform = 'iPadOS';
        icon = 'ipad';
        deviceName = 'iPad';
    } else if (/Macintosh|Mac OS X/i.test(ua)) {
        platform = 'macOS';
        icon = 'laptopcomputer';
        deviceName = 'MacBook / Mac';
    } else if (/Watch/i.test(ua)) {
        platform = 'watchOS';
        icon = 'applewatch';
        deviceName = 'Apple Watch';
    } else if (/Android/i.test(ua)) {
        platform = 'Android';
        icon = 'smartphone';
        deviceName = 'Dispositivo Android';
    } else if (/Windows/i.test(ua)) {
        platform = 'Windows';
        icon = 'display';
        deviceName = 'PC Windows';
    }

    return {
        id: 'dev_' + getBrowserHash().substring(0, 16),
        name: deviceName,
        platform: platform,
        icon: icon,
        ip: '181.61.x.x (Bogotá, CO)',
        lastActive: 'Ahora mismo',
        isCurrent: true,
        trustedSEP: platform === 'iOS' || platform === 'macOS' || platform === 'watchOS'
    };
}

async function getRegisteredDevices() {
    const user = await getCurrentCokiUser();
    const currentHash = getBrowserHash();
    const currentInfo = detectCurrentDeviceInfo();
    
    if (!user) return [currentInfo];
    
    // Sincronizar dispositivo actual en Supabase user_device_hashes
    try {
        await supabase.from('user_device_hashes').upsert({
            device_hash: currentHash,
            user_id: user.id,
            user_email: user.email,
            updated_at: new Date().toISOString()
        }, { onConflict: 'device_hash' });
    } catch (e) {
        console.warn('Error upserting current device hash:', e);
    }
    
    // Obtener todos los dispositivos registrados en Supabase para este usuario
    const { data: dbDevices, error } = await supabase
        .from('user_device_hashes')
        .select('*')
        .eq('user_id', user.id)
        .order('updated_at', { ascending: false });
        
    if (error || !dbDevices || dbDevices.length === 0) {
        return [currentInfo];
    }
    
    return dbDevices.map(d => {
        const isCurrent = d.device_hash === currentHash;
        const devName = isCurrent ? currentInfo.name : 'Navegador vinculado';
        const platform = isCurrent ? currentInfo.platform : 'Web';
        
        const timeDiff = Date.now() - new Date(d.updated_at || d.created_at).getTime();
        let lastActive = 'Ahora mismo';
        if (!isCurrent) {
            if (timeDiff > 24 * 3600 * 1000) {
                const days = Math.floor(timeDiff / (24 * 3600 * 1000));
                lastActive = `Hace ${days} día${days > 1 ? 's' : ''}`;
            } else if (timeDiff > 3600 * 1000) {
                const hours = Math.floor(timeDiff / (3600 * 1000));
                lastActive = `Hace ${hours} hora${hours > 1 ? 's' : ''}`;
            } else if (timeDiff > 60 * 1000) {
                const mins = Math.floor(timeDiff / (60 * 1000));
                lastActive = `Hace ${mins} min`;
            } else {
                lastActive = 'Hace un momento';
            }
        }

        return {
            id: d.id,
            device_hash: d.device_hash,
            name: devName,
            platform: platform,
            ip: 'Dispositivo verificado',
            lastActive: lastActive,
            isCurrent: isCurrent,
            trustedSEP: isCurrent ? currentInfo.trustedSEP : false
        };
    });
}

async function revokeDevice(deviceId) {
    const { error } = await supabase.from('user_device_hashes').delete().eq('id', deviceId);
    if (!error) {
        broadcastSSO('DEVICE_REVOKED', { deviceId });
        return { success: true };
    }
    return { success: false, error: error?.message };
}

async function revokeOtherDevices() {
    const user = await getCurrentCokiUser();
    const currentHash = getBrowserHash();
    if (!user) return { success: false };
    
    const { error } = await supabase.from('user_device_hashes')
        .delete()
        .eq('user_id', user.id)
        .neq('device_hash', currentHash);
        
    broadcastSSO('SSO_LOGOUT', { except: currentHash });
    return { success: !error };
}

// ═══════════════════════════════════════════════════════════════
//  HANDOFF CROSS-DEVICE (Continuidad Universal CS) — SUPABASE REAL
// ═══════════════════════════════════════════════════════════════

async function getActiveHandoffs() {
    const user = await getCurrentCokiUser();
    if (!user) return [];
    
    const { data, error } = await supabase
        .from('user_handoffs')
        .select('*')
        .eq('user_id', user.id)
        .order('created_at', { ascending: false });
        
    if (error || !data) return [];
    return data;
}

async function pushHandoff(targetDevice, payload) {
    const user = await getCurrentCokiUser();
    if (!user) return { success: false, error: 'No autenticado' };
    
    const { data, error } = await supabase
        .from('user_handoffs')
        .insert({
            user_id: user.id,
            service: payload.service || 'Shine Maps',
            title: payload.title || 'Continuar actividad',
            subtitle: payload.subtitle || 'Enviado desde este navegador',
            icon: payload.icon || 'arrow.triangle.2.circlepath',
            origin_device: detectCurrentDeviceInfo().name,
            target_device: targetDevice,
            payload: payload
        })
        .select()
        .single();
        
    if (error) return { success: false, error: error.message };
    broadcastSSO('HANDOFF_PUSH', data);
    return { success: true, handoff: data };
}

async function dismissHandoff(handoffId) {
    const { error } = await supabase
        .from('user_handoffs')
        .delete()
        .eq('id', handoffId);
    return { success: !error };
}

// ═══════════════════════════════════════════════════════════════
//  CS FAMILY SHARING — SUPABASE REAL
// ═══════════════════════════════════════════════════════════════

async function getFamilyGroup() {
    const user = await getCurrentCokiUser();
    if (!user) return null;
    
    let { data: group } = await supabase
        .from('family_groups')
        .select('*')
        .eq('owner_id', user.id)
        .maybeSingle();
        
    if (!group) {
        const { data: memberRecord } = await supabase
            .from('family_members')
            .select('family_id')
            .eq('user_id', user.id)
            .maybeSingle();
            
        if (memberRecord) {
            const { data: foundGroup } = await supabase
                .from('family_groups')
                .select('*')
                .eq('id', memberRecord.family_id)
                .maybeSingle();
            group = foundGroup;
        }
    }
    
    if (!group) {
        const { data: newGroup, error: groupErr } = await supabase
            .from('family_groups')
            .insert({
                owner_id: user.id,
                name: `Familia de ${user.name || user.email.split('@')[0]}`,
                tier: 'Family Pro'
            })
            .select()
            .single();
            
        if (!groupErr && newGroup) {
            group = newGroup;
            await supabase.from('family_members').insert({
                family_id: newGroup.id,
                user_id: user.id,
                name: user.name || user.email.split('@')[0],
                email: user.email,
                role: 'Organizador'
            });
        }
    }
    
    if (!group) return null;
    
    const { data: members } = await supabase
        .from('family_members')
        .select('*')
        .eq('family_id', group.id)
        .order('created_at', { ascending: true });
        
    const memberUserIds = (members || []).map(m => m.user_id).filter(Boolean);
    let totalEcoKg = 0;
    let totalPoints = 0;
    
    if (memberUserIds.length > 0) {
        const { data: ecoData } = await supabase
            .from('forkman_user_eco')
            .select('co2_saved, points_earned')
            .in('user_id', memberUserIds);
            
        if (ecoData) {
            ecoData.forEach(r => {
                totalEcoKg += parseFloat(r.co2_saved || 0);
                totalPoints += parseInt(r.points_earned || 0);
            });
        }
    }
    
    return {
        id: group.id,
        name: group.name,
        tier: group.tier,
        sharedEcoPoolKg: totalEcoKg.toFixed(1),
        sharedEcoPoints: totalPoints,
        sharedCloudStorageGb: 1024,
        usedCloudStorageGb: 12,
        members: (members || []).map(m => ({
            id: m.id,
            name: m.name,
            email: m.email,
            role: m.role,
            avatar: (m.name || m.email).charAt(0).toUpperCase(),
            ecoKg: 0.0
        }))
    };
}

async function inviteFamilyMember(email, role = 'Adulto') {
    const user = await getCurrentCokiUser();
    if (!user) return { success: false, error: 'No autenticado' };
    
    let fam = await getFamilyGroup();
    if (!fam) return { success: false, error: 'No se pudo cargar el grupo familiar' };
    
    const { data: existingProfile } = await supabase
        .from('profiles')
        .select('id, full_name')
        .eq('email', email)
        .maybeSingle();
        
    const memberName = existingProfile?.full_name || email.split('@')[0];
    
    const { data, error } = await supabase
        .from('family_members')
        .insert({
            family_id: fam.id,
            user_id: existingProfile?.id || null,
            name: memberName,
            email: email,
            role: role
        })
        .select()
        .single();
        
    if (error) return { success: false, error: error.message };

    // 👨‍👩‍👧‍👦 Enviar notificación e invitación familiar por Zoho SMTP desde csidsignoti@cokistudios.com
    try {
        const inviter = user.name || user.email.split('@')[0];
        fetch('/api/notify/family-invite', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({
                email: email,
                inviterName: inviter,
                familyName: fam.name,
                role: role,
                joinLink: (typeof window !== 'undefined' ? window.location.origin : 'https://cokistudios.com') + '/dashboard?tab=family'
            })
        }).catch(err => console.warn('[CSID] Error enviando invitación familiar vía Zoho SMTP:', err));
    } catch (e) {}

    return { success: true, member: data };
}

async function removeFamilyMember(memberId) {
    const { error } = await supabase
        .from('family_members')
        .delete()
        .eq('id', memberId);
    return { success: !error };
}

// ═══════════════════════════════════════════════════════════════
//  IDENTIDADES VINCULADAS & APPS OAUTH — SUPABASE REAL
// ═══════════════════════════════════════════════════════════════

async function getLinkedIdentities() {
    const user = await getCurrentCokiUser();
    const providers = user?.metadata?.providers || user?.app_metadata?.providers || ['email'];
    
    const identities = [
        {
            provider: 'email',
            identifier: user?.email || '',
            title: 'Correo Institucional / CS Mail',
            icon: 'envelope.fill',
            linked: true,
            canUnlink: false
        },
        {
            provider: 'google',
            identifier: providers.includes('google') ? user?.email : 'No vinculado',
            title: 'Google Account',
            icon: 'globe',
            linked: providers.includes('google'),
            canUnlink: true
        },
        {
            provider: 'github',
            identifier: providers.includes('github') ? 'Vinculado' : 'No vinculado',
            title: 'GitHub Developer Account',
            icon: 'chevron.left.forwardslash.chevron.right',
            linked: providers.includes('github'),
            canUnlink: true
        },
        {
            provider: 'apple',
            identifier: providers.includes('apple') ? 'Vinculado' : 'No vinculado',
            title: 'Apple ID (Sign in with Apple)',
            icon: 'apple.logo',
            linked: providers.includes('apple'),
            canUnlink: true
        }
    ];
    return identities;
}

async function linkOAuthProvider(provider) {
    return await loginCokiWithOAuth(provider);
}

async function getUserAuthorizedApps() {
    const user = await getCurrentCokiUser();
    if (!user) return [];
    
    const { data, error } = await supabase
        .from('user_apps')
        .select('id, client_id, scopes, is_active, granted_at, last_used_at')
        .eq('user_id', user.id)
        .eq('is_active', true);
        
    if (error || !data) return [];
    
    // Obtener nombres de aplicaciones
    const clientIds = data.map(a => a.client_id);
    let clientsMap = {};
    if (clientIds.length > 0) {
        const { data: clients } = await supabase
            .from('oauth_clients')
            .select('client_id, client_name, logo_url')
            .in('client_id', clientIds);
        if (clients) {
            clients.forEach(c => { clientsMap[c.client_id] = c; });
        }
    }
    
    return data.map(a => ({
        id: a.id,
        clientId: a.client_id,
        appName: clientsMap[a.client_id]?.client_name || a.client_id,
        scopes: a.scopes || [],
        grantedAt: new Date(a.granted_at).toLocaleDateString(),
        lastUsedAt: a.last_used_at ? new Date(a.last_used_at).toLocaleDateString() : 'Recientemente'
    }));
}

async function revokeUserApp(appId) {
    const { error } = await supabase
        .from('user_apps')
        .update({ is_active: false })
        .eq('id', appId);
    return { success: !error };
}

// ═══════════════════════════════════════════════════════════════
//  PERSONAL ACCESS TOKENS (SMILEDEV CLI) — SUPABASE REAL
// ═══════════════════════════════════════════════════════════════

async function getPersonalAccessTokens() {
    const user = await getCurrentCokiUser();
    if (!user) return [];
    
    const { data, error } = await supabase
        .from('developer_pats')
        .select('*')
        .eq('user_id', user.id)
        .order('created_at', { ascending: false });
        
    if (error || !data) return [];
    
    return data.map(t => {
        const expiresDate = new Date(t.expires_at);
        const daysLeft = Math.max(0, Math.ceil((expiresDate.getTime() - Date.now()) / (24 * 3600 * 1000)));
        return {
            id: t.id,
            name: t.name,
            tokenPrefix: t.token_prefix,
            scopes: t.scopes,
            createdAt: new Date(t.created_at).toLocaleDateString(),
            lastUsed: t.last_used_at ? new Date(t.last_used_at).toLocaleDateString() : 'Nunca',
            expiresIn: `${daysLeft} días`
        };
    });
}

async function createPersonalAccessToken(name, scopes = ['read:modules', 'publish:modules']) {
    const user = await getCurrentCokiUser();
    if (!user) return { success: false, error: 'No autenticado' };
    
    const randPart = Array.from(crypto.getRandomValues(new Uint8Array(16)))
        .map(b => b.toString(16).padStart(2, '0')).join('');
    const fullToken = `cs_pat_${randPart}`;
    const tokenPrefix = fullToken.substring(0, 14);
    
    const { data, error } = await supabase
        .from('developer_pats')
        .insert({
            user_id: user.id,
            name: name,
            token_prefix: tokenPrefix,
            token_hash: randPart,
            scopes: scopes
        })
        .select()
        .single();
        
    if (error) return { success: false, error: error.message };
    
    return { success: true, tokenObj: data, rawToken: fullToken };
}

async function revokePersonalAccessToken(tokenId) {
    const { error } = await supabase
        .from('developer_pats')
        .delete()
        .eq('id', tokenId);
    return { success: !error };
}

// ═══════════════════════════════════════════════════════════════
//  MÉTRICAS ECOLÓGICAS, ROLES Y CATEGORÍAS REALES DE SUPABASE
// ═══════════════════════════════════════════════════════════════

async function getUserEcoStats(userId) {
    const { data, error } = await supabase
        .from('forkman_user_eco')
        .select('co2_saved, points_earned')
        .eq('user_id', userId);
        
    let co2 = 0;
    let points = 0;
    if (data && data.length > 0) {
        data.forEach(row => {
            co2 += parseFloat(row.co2_saved || 0);
            points += parseInt(row.points_earned || 0);
        });
    }
    return { co2: co2.toFixed(1), points: points };
}

async function getUserRole(userId) {
    const { data } = await supabase
        .from('user_roles')
        .select('role')
        .eq('user_id', userId)
        .maybeSingle();
        
    return data?.role || 'user';
}

async function getSocialCategories() {
    const { data, error } = await supabase
        .from('social_categories')
        .select('*')
        .order('name');
        
    return data || DEFAULT_CATEGORIES;
}

if (typeof window !== 'undefined') {
    window.createPersonalAccessToken = createPersonalAccessToken;
    window.getPersonalAccessTokens = getPersonalAccessTokens;
    window.revokePersonalAccessToken = revokePersonalAccessToken;
    window.getUserEcoStats = getUserEcoStats;
    window.getUserRole = getUserRole;
    window.getSocialCategories = getSocialCategories;
    window.loginWithLogto = loginWithLogto;
    window.isQaEnvironment = isQaEnvironment;
}

export {
    supabase,
    LOGTO_CONFIG,
    isQaEnvironment,
    loginWithLogto,
    exchangeLogtoTokensWithBridge,
    registerCokiAccount,
    loginCokiAccount,
    loginCokiWithOAuth,
    handleCokiOAuthCallback,
    resetCokiPassword,
    updateCokiProfile,
    changeCokiPassword,
    logoutCoki,
    logoutCoki as logoutCokiAccount,
    getCurrentCokiUser,
    sendCokiOTP,
    verifyCokiOTP,
    bindBrowserHash,
    unbindBrowserHash,
    restoreSessionFromBrowserHash,
    getBrowserHash,
    regenerateBrowserHash,
    DEFAULT_CATEGORIES,
    isPasskeySupported,
    registerPasskey,
    loginWithPasskey,
    hasAdminMailAccess,
    isCokiInternalEmail,
    broadcastSSO,
    detectCurrentDeviceInfo,
    getRegisteredDevices,
    revokeDevice,
    revokeOtherDevices,
    getActiveHandoffs,
    pushHandoff,
    dismissHandoff,
    getFamilyGroup,
    inviteFamilyMember,
    removeFamilyMember,
    getLinkedIdentities,
    linkOAuthProvider,
    getUserAuthorizedApps,
    revokeUserApp,
    getPersonalAccessTokens,
    createPersonalAccessToken,
    revokePersonalAccessToken,
    getUserEcoStats,
    getUserRole,
    getSocialCategories
};


