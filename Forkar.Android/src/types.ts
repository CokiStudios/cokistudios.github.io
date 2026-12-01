export interface SupabaseUserMetadata {
  full_name?: string;
  name?: string;
  avatar_url?: string;
  picture?: string;
  company?: string;
  role?: string;
}

export interface SupabaseUser {
  id: string;
  email?: string;
  user_metadata?: SupabaseUserMetadata;
}

export interface Post {
  id: string;
  user_id: string;
  author_name: string;
  author_avatar?: string | null;
  title: string;
  content: string;
  category?: string | null;
  image_url?: string | null;
  video_url?: string | null;
  likes_count: number;
  comments_count?: number;
  created_at: string;
}

export interface Comment {
  id: string;
  post_id: string;
  user_id: string;
  author_name: string;
  author_avatar?: string | null;
  content: string;
  created_at: string;
}

export interface EcoImpactSummary {
  co2Saved: number;
  ecoPoints: number;
}

export function resolveDisplayName(user: SupabaseUser | null): string {
  if (!user) return '';
  const metaName = user.user_metadata?.full_name?.trim() || user.user_metadata?.name?.trim();
  if (metaName) return metaName;
  const email = user.email?.toLowerCase() ?? '';
  if (email.endsWith('@privaterelay.appleid.com') || email.endsWith('@private.icloud.com')) {
    return 'Miembro CS';
  }
  const prefix = user.email?.split('@')[0];
  return prefix ? prefix.charAt(0).toUpperCase() + prefix.slice(1) : 'Miembro CS';
}

export function computeInitials(name?: string | null): string {
  const clean = (name ?? '').trim();
  if (!clean) return '?';
  const parts = clean.split(/\s+/);
  if (parts.length >= 2 && parts[0][0] && parts[1][0]) {
    return `${parts[0][0]}${parts[1][0]}`.toUpperCase();
  }
  return clean.slice(0, 1).toUpperCase();
}
