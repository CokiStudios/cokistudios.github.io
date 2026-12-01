import AsyncStorage from '@react-native-async-storage/async-storage';
import * as SecureStore from 'expo-secure-store';
import { Comment, EcoImpactSummary, Post, resolveDisplayName, SupabaseUser } from '../types';

const SUPABASE_URL = 'https://cmkumxprmmhuinxfppxl.supabase.co';
const SUPABASE_ANON_KEY =
  'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImNta3VteHBybW1odWlueGZwcHhsIiwicm9sZSI6ImFub24iLCJpYXQiOjE3Nzc0OTkxNzEsImV4cCI6MjA5MzA3NTE3MX0.BNbSSxoObXMGpyin4-3udSM6ricoTO57Zaade5dTfxQ';

const TOKEN_KEY = 'forkar_supabase_access_token';
const USER_KEY = 'forkar_supabase_user';
const BLOCKED_KEY = 'forkar_blocked_user_ids';
const ECO_CO2_KEY = 'forkar_co2_saved';
const ECO_PTS_KEY = 'forkar_eco_points';

export const LEGAL_URLS = {
  privacy: 'https://cokistudios.com/privacy.html',
  terms: 'https://cokistudios.com/terms.html',
  deleteAccountWeb: 'https://cokistudios.com/privacy.html#delete-account',
};

class SupabaseService {
  private accessToken: string | null = null;
  private currentUser: SupabaseUser | null = null;
  private blockedUserIds: Set<string> = new Set();

  async restoreSession(): Promise<SupabaseUser | null> {
    try {
      const token = await SecureStore.getItemAsync(TOKEN_KEY);
      const rawUser = await AsyncStorage.getItem(USER_KEY);
      const rawBlocked = await AsyncStorage.getItem(BLOCKED_KEY);
      if (rawBlocked) {
        const parsed: string[] = JSON.parse(rawBlocked);
        this.blockedUserIds = new Set(parsed.map((id) => id.toLowerCase()));
      }
      if (token && rawUser) {
        this.accessToken = token;
        this.currentUser = JSON.parse(rawUser);
        return this.currentUser;
      }
    } catch {
      // Fallback limpio si el almacén seguro aún no tiene sesión
    }
    return null;
  }

  getUser(): SupabaseUser | null {
    return this.currentUser;
  }

  getBlockedIds(): Set<string> {
    return this.blockedUserIds;
  }

  private headers(extra?: Record<string, string>): Record<string, string> {
    return {
      apikey: SUPABASE_ANON_KEY,
      Authorization: `Bearer ${this.accessToken ?? SUPABASE_ANON_KEY}`,
      'Content-Type': 'application/json',
      ...extra,
    };
  }

  async signIn(email: string, password: string): Promise<SupabaseUser> {
    const res = await fetch(`${SUPABASE_URL}/auth/v1/token?grant_type=password`, {
      method: 'POST',
      headers: this.headers(),
      body: JSON.stringify({ email: email.trim(), password }),
    });
    const data = await res.json();
    if (!res.ok) {
      throw new Error(data.error_description || data.msg || 'Credenciales inválidas');
    }
    this.accessToken = data.access_token;
    this.currentUser = data.user;
    await SecureStore.setItemAsync(TOKEN_KEY, data.access_token);
    await AsyncStorage.setItem(USER_KEY, JSON.stringify(data.user));
    return data.user;
  }

  async signUp(email: string, password: string, fullName: string): Promise<SupabaseUser | null> {
    const res = await fetch(`${SUPABASE_URL}/auth/v1/signup`, {
      method: 'POST',
      headers: this.headers(),
      body: JSON.stringify({
        email: email.trim(),
        password,
        data: { full_name: fullName.trim(), name: fullName.trim() },
      }),
    });
    const data = await res.json();
    if (!res.ok) {
      throw new Error(data.error_description || data.msg || 'No se pudo registrar la cuenta');
    }
    if (data.access_token && data.user) {
      this.accessToken = data.access_token;
      this.currentUser = data.user;
      await SecureStore.setItemAsync(TOKEN_KEY, data.access_token);
      await AsyncStorage.setItem(USER_KEY, JSON.stringify(data.user));
      return data.user;
    }
    return data.user ?? null;
  }

  async sendPasswordReset(email: string): Promise<void> {
    const res = await fetch(`${SUPABASE_URL}/auth/v1/recover`, {
      method: 'POST',
      headers: this.headers(),
      body: JSON.stringify({ email: email.trim() }),
    });
    if (!res.ok) {
      throw new Error('No se pudo enviar el enlace de recuperación');
    }
  }

  async signOut(): Promise<void> {
    this.accessToken = null;
    this.currentUser = null;
    await SecureStore.deleteItemAsync(TOKEN_KEY);
    await AsyncStorage.removeItem(USER_KEY);
  }

  async updateProfile(fullName: string, company?: string, role?: string): Promise<SupabaseUser> {
    if (!this.accessToken) throw new Error('Inicia sesión primero');
    const res = await fetch(`${SUPABASE_URL}/auth/v1/user`, {
      method: 'PUT',
      headers: this.headers(),
      body: JSON.stringify({
        data: {
          full_name: fullName.trim(),
          name: fullName.trim(),
          company: company?.trim() || undefined,
          role: role?.trim() || undefined,
        },
      }),
    });
    const updated = await res.json();
    if (!res.ok) {
      throw new Error(updated.msg || 'Error actualizando perfil');
    }
    this.currentUser = updated;
    await AsyncStorage.setItem(USER_KEY, JSON.stringify(updated));
    return updated;
  }

  async deleteAccount(): Promise<void> {
    if (!this.currentUser) throw new Error('No hay sesión activa');
    const uid = this.currentUser.id.toLowerCase();
    const deleteHeaders = this.headers();

    await Promise.allSettled([
      fetch(`${SUPABASE_URL}/rest/v1/comments?user_id=eq.${uid}`, { method: 'DELETE', headers: deleteHeaders }),
      fetch(`${SUPABASE_URL}/rest/v1/likes?user_id=eq.${uid}`, { method: 'DELETE', headers: deleteHeaders }),
      fetch(`${SUPABASE_URL}/rest/v1/posts?user_id=eq.${uid}`, { method: 'DELETE', headers: deleteHeaders }),
      fetch(`${SUPABASE_URL}/rest/v1/user_eco_impact?user_id=eq.${uid}`, { method: 'DELETE', headers: deleteHeaders }),
      fetch(`${SUPABASE_URL}/rest/v1/profiles?id=eq.${uid}`, { method: 'DELETE', headers: deleteHeaders }),
      fetch(`${SUPABASE_URL}/rest/v1/rpc/delete_user_account`, { method: 'POST', headers: deleteHeaders, body: '{}' }),
    ]);

    await AsyncStorage.multiRemove([USER_KEY, ECO_CO2_KEY, ECO_PTS_KEY, BLOCKED_KEY]);
    await SecureStore.deleteItemAsync(TOKEN_KEY);
    this.accessToken = null;
    this.currentUser = null;
  }

  async fetchPosts(category?: string | null): Promise<Post[]> {
    const params = new URLSearchParams({
      select: '*',
      order: 'created_at.desc',
      limit: '60',
    });
    if (category && category !== 'Todos') {
      params.set('category', `eq.${category}`);
    }
    const res = await fetch(`${SUPABASE_URL}/rest/v1/posts?${params.toString()}`, {
      headers: this.headers(),
    });
    if (!res.ok) {
      throw new Error('Error cargando publicaciones');
    }
    const posts: Post[] = await res.json();
    return posts.filter((p) => !this.blockedUserIds.has((p.user_id || '').toLowerCase()));
  }

  async createPost(title: string, content: string, category: string, imageUrl?: string): Promise<Post> {
    if (!this.currentUser) throw new Error('Inicia sesión para publicar');
    const payload: Record<string, unknown> = {
      user_id: this.currentUser.id.toLowerCase(),
      author_name: resolveDisplayName(this.currentUser),
      author_avatar: this.currentUser.user_metadata?.avatar_url ?? null,
      title: title.trim(),
      content: content.trim(),
      category,
      likes_count: 0,
    };
    if (imageUrl?.trim()) {
      payload.image_url = imageUrl.trim();
    }

    const res = await fetch(`${SUPABASE_URL}/rest/v1/posts`, {
      method: 'POST',
      headers: this.headers({ Prefer: 'return=representation' }),
      body: JSON.stringify(payload),
    });
    const rows = await res.json();
    if (!res.ok || !Array.isArray(rows) || !rows[0]) {
      throw new Error('No se pudo crear la publicación');
    }
    return rows[0];
  }

  async fetchComments(postId: string): Promise<Comment[]> {
    const params = new URLSearchParams({
      post_id: `eq.${postId}`,
      order: 'created_at.asc',
    });
    const res = await fetch(`${SUPABASE_URL}/rest/v1/comments?${params.toString()}`, {
      headers: this.headers(),
    });
    if (!res.ok) return [];
    const comments: Comment[] = await res.json();
    return comments.filter((c) => !this.blockedUserIds.has((c.user_id || '').toLowerCase()));
  }

  async addComment(postId: string, content: string): Promise<Comment> {
    if (!this.currentUser) throw new Error('Inicia sesión para comentar');
    const res = await fetch(`${SUPABASE_URL}/rest/v1/comments`, {
      method: 'POST',
      headers: this.headers({ Prefer: 'return=representation' }),
      body: JSON.stringify({
        post_id: postId,
        user_id: this.currentUser.id.toLowerCase(),
        author_name: resolveDisplayName(this.currentUser),
        author_avatar: this.currentUser.user_metadata?.avatar_url ?? null,
        content: content.trim(),
      }),
    });
    const rows = await res.json();
    if (!res.ok || !Array.isArray(rows) || !rows[0]) {
      throw new Error('No se pudo publicar el comentario');
    }
    return rows[0];
  }

  async toggleLike(post: Post, currentlyLiked: boolean): Promise<{ liked: boolean; count: number }> {
    if (!this.currentUser) throw new Error('Inicia sesión para dar Like');
    const uid = this.currentUser.id.toLowerCase();
    const nextCount = Math.max(0, post.likes_count + (currentlyLiked ? -1 : 1));

    if (currentlyLiked) {
      await fetch(`${SUPABASE_URL}/rest/v1/likes?post_id=eq.${post.id}&user_id=eq.${uid}`, {
        method: 'DELETE',
        headers: this.headers(),
      });
    } else {
      await fetch(`${SUPABASE_URL}/rest/v1/likes`, {
        method: 'POST',
        headers: this.headers(),
        body: JSON.stringify({ post_id: post.id, user_id: uid }),
      });
    }

    await fetch(`${SUPABASE_URL}/rest/v1/posts?id=eq.${post.id}`, {
      method: 'PATCH',
      headers: this.headers(),
      body: JSON.stringify({ likes_count: nextCount }),
    });

    return { liked: !currentlyLiked, count: nextCount };
  }

  async checkIfLiked(postId: string): Promise<boolean> {
    if (!this.currentUser) return false;
    const uid = this.currentUser.id.toLowerCase();
    const res = await fetch(
      `${SUPABASE_URL}/rest/v1/likes?post_id=eq.${postId}&user_id=eq.${uid}&select=id`,
      { headers: this.headers() }
    );
    if (!res.ok) return false;
    const rows = await res.json();
    return Array.isArray(rows) && rows.length > 0;
  }

  async blockUser(targetUserId: string): Promise<void> {
    const clean = targetUserId.toLowerCase();
    this.blockedUserIds.add(clean);
    await AsyncStorage.setItem(BLOCKED_KEY, JSON.stringify(Array.from(this.blockedUserIds)));
    if (this.currentUser) {
      await fetch(`${SUPABASE_URL}/rest/v1/blocked_users`, {
        method: 'POST',
        headers: this.headers(),
        body: JSON.stringify({
          blocker_id: this.currentUser.id.toLowerCase(),
          blocked_id: clean,
        }),
      }).catch(() => {});
    }
  }

  async reportContent(targetId: string, reason: string): Promise<void> {
    await fetch(`${SUPABASE_URL}/rest/v1/reports`, {
      method: 'POST',
      headers: this.headers(),
      body: JSON.stringify({
        target_id: targetId,
        reporter_id: this.currentUser?.id?.toLowerCase() ?? null,
        reason,
      }),
    }).catch(() => {});
  }

  async loadEcoImpact(): Promise<EcoImpactSummary> {
    const localCo2 = parseFloat((await AsyncStorage.getItem(ECO_CO2_KEY)) ?? '0') || 0;
    const localPts = parseInt((await AsyncStorage.getItem(ECO_PTS_KEY)) ?? '0', 10) || 0;

    if (!this.currentUser) {
      return { co2Saved: localCo2, ecoPoints: localPts };
    }

    try {
      const uid = this.currentUser.id.toLowerCase();
      const res = await fetch(
        `${SUPABASE_URL}/rest/v1/user_eco_impact?user_id=eq.${uid}&select=co2_saved,points_earned`,
        { headers: this.headers() }
      );
      if (res.ok) {
        const rows: Array<{ co2_saved?: number; points_earned?: number }> = await res.json();
        if (Array.isArray(rows) && rows.length > 0) {
          const remoteCo2 = rows.reduce((acc, r) => acc + (Number(r.co2_saved) || 0), 0);
          const remotePts = rows.reduce((acc, r) => acc + (Number(r.points_earned) || 0), 0);
          const mergedCo2 = Math.max(localCo2, Number(remoteCo2.toFixed(2)));
          const mergedPts = Math.max(localPts, remotePts);
          await AsyncStorage.setItem(ECO_CO2_KEY, String(mergedCo2));
          await AsyncStorage.setItem(ECO_PTS_KEY, String(mergedPts));
          return { co2Saved: mergedCo2, ecoPoints: mergedPts };
        }
      }
    } catch {
      // Mantiene caché local si no hay red temporalmente
    }

    return { co2Saved: localCo2, ecoPoints: localPts };
  }

  async recordEcoAction(co2Delta: number, pointsDelta: number, actionLabel: string): Promise<EcoImpactSummary> {
    const current = await this.loadEcoImpact();
    const nextCo2 = Math.max(0, Number((current.co2Saved + co2Delta).toFixed(2)));
    const nextPts = Math.max(0, current.ecoPoints + pointsDelta);

    await AsyncStorage.setItem(ECO_CO2_KEY, String(nextCo2));
    await AsyncStorage.setItem(ECO_PTS_KEY, String(nextPts));

    if (this.currentUser && co2Delta > 0) {
      await fetch(`${SUPABASE_URL}/rest/v1/user_eco_impact`, {
        method: 'POST',
        headers: this.headers(),
        body: JSON.stringify({
          user_id: this.currentUser.id.toLowerCase(),
          action_id: actionLabel,
          co2_saved: co2Delta,
          points_earned: pointsDelta,
        }),
      }).catch(() => {});
    }

    return { co2Saved: nextCo2, ecoPoints: nextPts };
  }
}

export const supabase = new SupabaseService();
