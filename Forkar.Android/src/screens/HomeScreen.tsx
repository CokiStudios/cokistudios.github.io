import React, { useCallback, useEffect, useState } from 'react';
import {
  ActivityIndicator,
  Alert,
  FlatList,
  Image,
  Linking,
  Modal,
  Pressable,
  RefreshControl,
  ScrollView,
  StyleSheet,
  Text,
  TextInput,
  View,
} from 'react-native';
import * as Haptics from 'expo-haptics';
import { AvatarPlaceholder } from '../components/AvatarPlaceholder';
import { supabase } from '../services/supabase';
import { ForkarPalette } from '../theme';
import { Comment, Post, SupabaseUser } from '../types';

const CATEGORIES = ['Todos', 'Comunidad', 'Movilidad', 'Sostenibilidad', 'Tecnología'];

interface HomeProps {
  theme: ForkarPalette;
  user: SupabaseUser | null;
  onRequireLogin: () => void;
}

export const HomeScreen: React.FC<HomeProps> = ({ theme, user, onRequireLogin }) => {
  const [posts, setPosts] = useState<Post[]>([]);
  const [selectedCategory, setSelectedCategory] = useState<string>('Todos');
  const [loading, setLoading] = useState<boolean>(true);
  const [refreshing, setRefreshing] = useState<boolean>(false);

  // Composer Modal
  const [showCreate, setShowCreate] = useState<boolean>(false);
  const [newTitle, setNewTitle] = useState<string>('');
  const [newContent, setNewContent] = useState<string>('');
  const [newCategory, setNewCategory] = useState<string>('Comunidad');
  const [newImageUrl, setNewImageUrl] = useState<string>('');
  const [submittingPost, setSubmittingPost] = useState<boolean>(false);

  // Post Detail Modal
  const [activePost, setActivePost] = useState<Post | null>(null);
  const [comments, setComments] = useState<Comment[]>([]);
  const [loadingComments, setLoadingComments] = useState<boolean>(false);
  const [commentText, setCommentText] = useState<string>('');
  const [isLiked, setIsLiked] = useState<boolean>(false);

  const loadFeed = useCallback(async (isPull = false) => {
    if (isPull) setRefreshing(true);
    else setLoading(true);
    try {
      const data = await supabase.fetchPosts(selectedCategory);
      setPosts(data);
    } catch (err: any) {
      Alert.alert('Forkar', err?.message || 'No se pudo cargar el feed');
    } finally {
      setLoading(false);
      setRefreshing(false);
    }
  }, [selectedCategory]);

  useEffect(() => {
    loadFeed();
  }, [loadFeed]);

  const openPostDetail = async (post: Post) => {
    setActivePost(post);
    setLoadingComments(true);
    try {
      const [fetchedComments, liked] = await Promise.all([
        supabase.fetchComments(post.id),
        supabase.checkIfLiked(post.id),
      ]);
      setComments(fetchedComments);
      setIsLiked(liked);
    } finally {
      setLoadingComments(false);
    }
  };

  const handleCreatePost = async () => {
    if (!user) {
      onRequireLogin();
      return;
    }
    if (!newTitle.trim() || !newContent.trim()) {
      Alert.alert('Forkar', 'Completa el título y el contenido de tu publicación.');
      return;
    }
    setSubmittingPost(true);
    try {
      const created = await supabase.createPost(newTitle, newContent, newCategory, newImageUrl);
      setPosts((prev) => [created, ...prev]);
      setNewTitle('');
      setNewContent('');
      setNewImageUrl('');
      setShowCreate(false);
      Haptics.notificationAsync(Haptics.NotificationFeedbackType.Success);
    } catch (err: any) {
      Alert.alert('Error', err?.message || 'No se pudo publicar');
    } finally {
      setSubmittingPost(false);
    }
  };

  const handleToggleLike = async () => {
    if (!activePost) return;
    if (!user) {
      onRequireLogin();
      return;
    }
    try {
      const result = await supabase.toggleLike(activePost, isLiked);
      setIsLiked(result.liked);
      const updated = { ...activePost, likes_count: result.count };
      setActivePost(updated);
      setPosts((prev) => prev.map((p) => (p.id === updated.id ? updated : p)));
      Haptics.impactAsync(Haptics.ImpactFeedbackStyle.Light);
    } catch (err: any) {
      Alert.alert('Forkar', err?.message || 'Error actualizando Like');
    }
  };

  const handleSendComment = async () => {
    if (!activePost) return;
    if (!user) {
      onRequireLogin();
      return;
    }
    if (!commentText.trim()) return;
    try {
      const created = await supabase.addComment(activePost.id, commentText);
      setComments((prev) => [...prev, created]);
      setCommentText('');
      Haptics.impactAsync(Haptics.ImpactFeedbackStyle.Light);
    } catch (err: any) {
      Alert.alert('Forkar', err?.message || 'Error al comentar');
    }
  };

  const openAuthorInCSMS = async (post: Post) => {
    const url = `csms://dm?userId=${encodeURIComponent(post.user_id)}&name=${encodeURIComponent(post.author_name)}`;
    const supported = await Linking.canOpenURL(url).catch(() => false);
    if (supported) {
      await Linking.openURL(url);
    } else {
      Alert.alert(
        'Abrir CSMS',
        'CSMS ahora es una app independiente de mensajería cifrada. Instala o abre CSMS para chatear con este miembro.'
      );
    }
  };

  const handleReportOrBlock = (post: Post) => {
    Alert.alert('Moderación Comunitaria', `¿Qué deseas hacer con la publicación de ${post.author_name}?`, [
      {
        text: 'Reportar contenido',
        onPress: async () => {
          await supabase.reportContent(post.id, 'Contenido reportado desde Forkar Android');
          Alert.alert('Gracias', 'El reporte fue enviado al equipo de moderación de Coki Studios.');
        },
      },
      {
        text: 'Bloquear usuario',
        style: 'destructive',
        onPress: async () => {
          await supabase.blockUser(post.user_id);
          setPosts((prev) => prev.filter((p) => p.user_id !== post.user_id));
          setActivePost(null);
        },
      },
      { text: 'Cancelar', style: 'cancel' },
    ]);
  };

  const formatDate = (iso: string) => {
    const d = new Date(iso);
    if (Number.isNaN(d.getTime())) return '';
    return d.toLocaleDateString('es-CO', { day: 'numeric', month: 'short' });
  };

  return (
    <View style={[styles.container, { backgroundColor: theme.bg }]}>
      {/* Header */}
      <View style={[styles.header, { borderBottomColor: theme.border }]}>
        <View>
          <Text style={[styles.brandLabel, { color: theme.accent }]}>COKI STUDIOS</Text>
          <Text style={[styles.headerTitle, { color: theme.text }]}>Forkar</Text>
        </View>
        <Pressable
          onPress={() => (user ? setShowCreate(true) : onRequireLogin())}
          style={[styles.newPostBtn, { backgroundColor: theme.accent }]}
        >
          <Text style={styles.newPostBtnText}>+ Publicar</Text>
        </Pressable>
      </View>

      {/* Category Pills */}
      <View style={styles.categoriesWrap}>
        <ScrollView horizontal showsHorizontalScrollIndicator={false} contentContainerStyle={styles.categoriesRow}>
          {CATEGORIES.map((cat) => {
            const selected = selectedCategory === cat;
            return (
              <Pressable
                key={cat}
                onPress={() => setSelectedCategory(cat)}
                style={[
                  styles.categoryChip,
                  {
                    backgroundColor: selected ? theme.accent : theme.card,
                    borderColor: selected ? theme.accent : theme.border,
                  },
                ]}
              >
                <Text style={{ color: selected ? '#FFFFFF' : theme.textSub, fontWeight: '700', fontSize: 12 }}>
                  {cat}
                </Text>
              </Pressable>
            );
          })}
        </ScrollView>
      </View>

      {/* Feed */}
      {loading ? (
        <View style={styles.centerBox}>
          <ActivityIndicator size="large" color={theme.accent} />
        </View>
      ) : (
        <FlatList
          data={posts}
          keyExtractor={(item) => item.id}
          contentContainerStyle={styles.listContent}
          refreshControl={
            <RefreshControl refreshing={refreshing} onRefresh={() => loadFeed(true)} tintColor={theme.accent} />
          }
          ListEmptyComponent={
            <View style={styles.centerBox}>
              <Text style={[styles.emptyTitle, { color: theme.text }]}>Sin publicaciones aún</Text>
              <Text style={{ color: theme.textSub, textAlign: 'center', marginTop: 4 }}>
                Sé el primero en compartir una novedad con la comunidad de Forkar.
              </Text>
            </View>
          }
          renderItem={({ item }) => (
            <Pressable
              onPress={() => openPostDetail(item)}
              style={[styles.postCard, { backgroundColor: theme.card, borderColor: theme.border }]}
            >
              <View style={styles.authorRow}>
                <AvatarPlaceholder name={item.author_name} avatarUrl={item.author_avatar} size={38} accentColor={theme.accent} />
                <View style={styles.authorMeta}>
                  <Text style={[styles.authorName, { color: theme.text }]} numberOfLines={1}>
                    {item.author_name}
                  </Text>
                  <Text style={{ color: theme.textSub, fontSize: 12 }}>{formatDate(item.created_at)}</Text>
                </View>
                {item.category ? (
                  <View style={[styles.catBadge, { backgroundColor: theme.cardElevated }]}>
                    <Text style={{ color: theme.accent, fontSize: 11, fontWeight: '800' }}>{item.category}</Text>
                  </View>
                ) : null}
              </View>

              <Text style={[styles.postTitle, { color: theme.text }]}>{item.title}</Text>
              <Text style={[styles.postBody, { color: theme.textSub }]} numberOfLines={4}>
                {item.content}
              </Text>

              {item.image_url ? (
                <Image source={{ uri: item.image_url }} style={styles.postImage} resizeMode="cover" />
              ) : null}

              <View style={styles.postFooter}>
                <Text style={{ color: theme.textSub, fontSize: 12, fontWeight: '700' }}>
                  ♥ {item.likes_count || 0} Likes
                </Text>
                <Text style={{ color: theme.accent, fontSize: 12, fontWeight: '700' }}>Ver conversación →</Text>
              </View>
            </Pressable>
          )}
        />
      )}

      {/* Create Post Modal */}
      <Modal visible={showCreate} animationType="slide" presentationStyle="pageSheet" onRequestClose={() => setShowCreate(false)}>
        <View style={[styles.modalContainer, { backgroundColor: theme.bg }]}>
          <View style={[styles.header, { borderBottomColor: theme.border }]}>
            <Pressable onPress={() => setShowCreate(false)}>
              <Text style={{ color: theme.textSub, fontWeight: '700' }}>Cancelar</Text>
            </Pressable>
            <Text style={[styles.modalTitle, { color: theme.text }]}>Nueva Publicación</Text>
            <Pressable onPress={handleCreatePost} disabled={submittingPost}>
              <Text style={{ color: theme.accent, fontWeight: '800' }}>
                {submittingPost ? 'Enviando...' : 'Publicar'}
              </Text>
            </Pressable>
          </View>

          <ScrollView contentContainerStyle={styles.formContent}>
            <ScrollView horizontal showsHorizontalScrollIndicator={false} style={{ marginBottom: 14 }}>
              {CATEGORIES.filter((c) => c !== 'Todos').map((cat) => (
                <Pressable
                  key={cat}
                  onPress={() => setNewCategory(cat)}
                  style={[
                    styles.categoryChip,
                    {
                      backgroundColor: newCategory === cat ? theme.accent : theme.card,
                      borderColor: newCategory === cat ? theme.accent : theme.border,
                      marginRight: 8,
                    },
                  ]}
                >
                  <Text style={{ color: newCategory === cat ? '#FFFFFF' : theme.textSub, fontWeight: '700', fontSize: 12 }}>
                    {cat}
                  </Text>
                </Pressable>
              ))}
            </ScrollView>

            <TextInput
              value={newTitle}
              onChangeText={setNewTitle}
              placeholder="Título de la publicación"
              placeholderTextColor={theme.textSub}
              style={[styles.input, { backgroundColor: theme.card, borderColor: theme.border, color: theme.text }]}
            />
            <TextInput
              value={newContent}
              onChangeText={setNewContent}
              placeholder="Comparte tu idea, ruta o iniciativa..."
              placeholderTextColor={theme.textSub}
              multiline
              style={[
                styles.input,
                styles.textArea,
                { backgroundColor: theme.card, borderColor: theme.border, color: theme.text },
              ]}
            />
            <TextInput
              value={newImageUrl}
              onChangeText={setNewImageUrl}
              placeholder="URL de imagen opcional (https://...)"
              placeholderTextColor={theme.textSub}
              autoCapitalize="none"
              style={[styles.input, { backgroundColor: theme.card, borderColor: theme.border, color: theme.text }]}
            />
          </ScrollView>
        </View>
      </Modal>

      {/* Post Detail Modal */}
      <Modal visible={!!activePost} animationType="slide" onRequestClose={() => setActivePost(null)}>
        {activePost ? (
          <View style={[styles.modalContainer, { backgroundColor: theme.bg }]}>
            <View style={[styles.header, { borderBottomColor: theme.border }]}>
              <Pressable onPress={() => setActivePost(null)}>
                <Text style={{ color: theme.accent, fontWeight: '800' }}>← Volver</Text>
              </Pressable>
              <Pressable onPress={() => handleReportOrBlock(activePost)}>
                <Text style={{ color: theme.danger, fontWeight: '700', fontSize: 13 }}>Reportar / Bloquear</Text>
              </Pressable>
            </View>

            <ScrollView contentContainerStyle={styles.formContent}>
              <View style={styles.authorRow}>
                <AvatarPlaceholder name={activePost.author_name} avatarUrl={activePost.author_avatar} size={42} accentColor={theme.accent} />
                <View style={styles.authorMeta}>
                  <Text style={[styles.authorName, { color: theme.text }]}>{activePost.author_name}</Text>
                  <Text style={{ color: theme.textSub, fontSize: 12 }}>{formatDate(activePost.created_at)}</Text>
                </View>
                {user && user.id !== activePost.user_id ? (
                  <Pressable
                    onPress={() => openAuthorInCSMS(activePost)}
                    style={[styles.csmsBtn, { backgroundColor: theme.cardElevated, borderColor: theme.border }]}
                  >
                    <Text style={{ color: theme.accent, fontWeight: '800', fontSize: 12 }}>Mensaje CSMS</Text>
                  </Pressable>
                ) : null}
              </View>

              <Text style={[styles.detailTitle, { color: theme.text }]}>{activePost.title}</Text>
              <Text style={[styles.detailBody, { color: theme.text }]}>{activePost.content}</Text>

              {activePost.image_url ? (
                <Image source={{ uri: activePost.image_url }} style={styles.postImage} resizeMode="cover" />
              ) : null}

              <View style={styles.detailActions}>
                <Pressable
                  onPress={handleToggleLike}
                  style={[
                    styles.likeBtn,
                    {
                      backgroundColor: isLiked ? theme.danger : theme.card,
                      borderColor: isLiked ? theme.danger : theme.border,
                    },
                  ]}
                >
                  <Text style={{ color: isLiked ? '#FFFFFF' : theme.text, fontWeight: '800' }}>
                    ♥ {activePost.likes_count || 0} Likes
                  </Text>
                </Pressable>
              </View>

              <Text style={[styles.sectionHeader, { color: theme.text }]}>
                Comentarios ({comments.length})
              </Text>

              {loadingComments ? (
                <ActivityIndicator color={theme.accent} style={{ marginVertical: 16 }} />
              ) : comments.length === 0 ? (
                <Text style={{ color: theme.textSub, marginVertical: 12 }}>Aún no hay comentarios.</Text>
              ) : (
                comments.map((c) => (
                  <View key={c.id} style={[styles.commentCard, { backgroundColor: theme.card, borderColor: theme.border }]}>
                    <Text style={{ color: theme.text, fontWeight: '700', fontSize: 13 }}>{c.author_name}</Text>
                    <Text style={{ color: theme.textSub, marginTop: 4, fontSize: 14 }}>{c.content}</Text>
                  </View>
                ))
              )}
            </ScrollView>

            <View style={[styles.commentComposer, { backgroundColor: theme.card, borderTopColor: theme.border }]}>
              <TextInput
                value={commentText}
                onChangeText={setCommentText}
                placeholder="Escribe un comentario..."
                placeholderTextColor={theme.textSub}
                style={[styles.commentInput, { color: theme.text, backgroundColor: theme.cardElevated }]}
              />
              <Pressable onPress={handleSendComment} style={[styles.sendBtn, { backgroundColor: theme.accent }]}>
                <Text style={{ color: '#FFFFFF', fontWeight: '800' }}>Enviar</Text>
              </Pressable>
            </View>
          </View>
        ) : null}
      </Modal>
    </View>
  );
};

const styles = StyleSheet.create({
  container: { flex: 1 },
  header: {
    flexDirection: 'row',
    alignItems: 'center',
    justifyContent: 'space-between',
    paddingHorizontal: 18,
    paddingVertical: 14,
    borderBottomWidth: 1,
  },
  brandLabel: { fontSize: 10, fontWeight: '900', letterSpacing: 1.4 },
  headerTitle: { fontSize: 24, fontWeight: '900' },
  newPostBtn: { paddingHorizontal: 14, paddingVertical: 9, borderRadius: 12 },
  newPostBtnText: { color: '#FFFFFF', fontWeight: '800', fontSize: 13 },
  categoriesWrap: { paddingVertical: 10 },
  categoriesRow: { paddingHorizontal: 16, gap: 8 },
  categoryChip: { paddingHorizontal: 14, paddingVertical: 8, borderRadius: 20, borderWidth: 1 },
  listContent: { padding: 16, gap: 14 },
  centerBox: { flex: 1, alignItems: 'center', justifyContent: 'center', padding: 32 },
  emptyTitle: { fontSize: 18, fontWeight: '800' },
  postCard: { padding: 16, borderRadius: 18, borderWidth: 1, gap: 10 },
  authorRow: { flexDirection: 'row', alignItems: 'center', gap: 10 },
  authorMeta: { flex: 1 },
  authorName: { fontSize: 15, fontWeight: '800' },
  catBadge: { paddingHorizontal: 10, paddingVertical: 4, borderRadius: 8 },
  postTitle: { fontSize: 18, fontWeight: '800' },
  postBody: { fontSize: 14, lineHeight: 20 },
  postImage: { width: '100%', aspectRatio: 16 / 9, borderRadius: 12, marginTop: 4 },
  postFooter: { flexDirection: 'row', justifyContent: 'space-between', alignItems: 'center', marginTop: 4 },
  modalContainer: { flex: 1 },
  modalTitle: { fontSize: 16, fontWeight: '800' },
  formContent: { padding: 18, gap: 12 },
  input: { borderWidth: 1, borderRadius: 12, paddingHorizontal: 14, paddingVertical: 12, fontSize: 15 },
  textArea: { minHeight: 140, textAlignVertical: 'top' },
  csmsBtn: { paddingHorizontal: 12, paddingVertical: 8, borderRadius: 10, borderWidth: 1 },
  detailTitle: { fontSize: 22, fontWeight: '900', marginTop: 6 },
  detailBody: { fontSize: 15, lineHeight: 22 },
  detailActions: { flexDirection: 'row', marginVertical: 8 },
  likeBtn: { paddingHorizontal: 16, paddingVertical: 10, borderRadius: 12, borderWidth: 1 },
  sectionHeader: { fontSize: 16, fontWeight: '800', marginTop: 8 },
  commentCard: { padding: 12, borderRadius: 12, borderWidth: 1 },
  commentComposer: {
    flexDirection: 'row',
    alignItems: 'center',
    padding: 12,
    gap: 10,
    borderTopWidth: 1,
  },
  commentInput: { flex: 1, borderRadius: 10, paddingHorizontal: 14, paddingVertical: 10, fontSize: 14 },
  sendBtn: { paddingHorizontal: 16, paddingVertical: 10, borderRadius: 10 },
});
