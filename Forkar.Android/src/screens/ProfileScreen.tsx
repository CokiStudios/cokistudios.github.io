import React, { useState } from 'react';
import {
  Alert,
  Linking,
  Pressable,
  ScrollView,
  StyleSheet,
  Text,
  TextInput,
  View,
} from 'react-native';
import { AvatarPlaceholder } from '../components/AvatarPlaceholder';
import { LEGAL_URLS, supabase } from '../services/supabase';
import { ForkarPalette } from '../theme';
import { resolveDisplayName, SupabaseUser } from '../types';

interface ProfileProps {
  theme: ForkarPalette;
  user: SupabaseUser | null;
  onUserChanged: (next: SupabaseUser | null) => void;
  onRequireLogin: () => void;
}

export const ProfileScreen: React.FC<ProfileProps> = ({
  theme,
  user,
  onUserChanged,
  onRequireLogin,
}) => {
  const [editing, setEditing] = useState<boolean>(false);
  const [fullName, setFullName] = useState<string>(resolveDisplayName(user));
  const [company, setCompany] = useState<string>(user?.user_metadata?.company ?? '');
  const [saving, setSaving] = useState<boolean>(false);

  const handleSaveProfile = async () => {
    setSaving(true);
    try {
      const updated = await supabase.updateProfile(fullName, company);
      onUserChanged(updated);
      setEditing(false);
      Alert.alert('Perfil actualizado', 'Tus datos de CS ID fueron sincronizados.');
    } catch (err: any) {
      Alert.alert('Error', err?.message || 'No se pudo actualizar el perfil');
    } finally {
      setSaving(false);
    }
  };

  const handleOpenCSMS = async () => {
    const canOpen = await Linking.canOpenURL('csms://').catch(() => false);
    if (canOpen) {
      await Linking.openURL('csms://');
    } else {
      Alert.alert(
        'CSMS Independiente',
        'CSMS funciona ahora como una aplicación independiente para tus chats cifrados de extremo a extremo.'
      );
    }
  };

  const handleDeleteAccount = () => {
    Alert.alert(
      'Eliminar Cuenta Permanentemente',
      'Esta acción es irreversible y eliminará tus publicaciones, puntos Eco y credenciales de CS ID.',
      [
        { text: 'Cancelar', style: 'cancel' },
        {
          text: 'Eliminar Cuenta',
          style: 'destructive',
          onPress: async () => {
            try {
              await supabase.deleteAccount();
              onUserChanged(null);
              Alert.alert('Cuenta eliminada', 'Tus datos han sido eliminados permanentemente.');
            } catch (err: any) {
              Alert.alert('Error', err?.message || 'No se pudo completar la solicitud');
            }
          },
        },
      ]
    );
  };

  return (
    <ScrollView style={[styles.container, { backgroundColor: theme.bg }]} contentContainerStyle={styles.content}>
      <View style={[styles.card, { backgroundColor: theme.card, borderColor: theme.border, alignItems: 'center' }]}>
        {user ? (
          <>
            <AvatarPlaceholder
              name={resolveDisplayName(user)}
              avatarUrl={user.user_metadata?.avatar_url}
              size={72}
              accentColor={theme.accent}
            />
            <Text style={[styles.nameText, { color: theme.text }]}>{resolveDisplayName(user)}</Text>
            {user.email ? <Text style={{ color: theme.textSub }}>{user.email}</Text> : null}

            {editing ? (
              <View style={styles.editForm}>
                <TextInput
                  value={fullName}
                  onChangeText={setFullName}
                  placeholder="Nombre completo"
                  placeholderTextColor={theme.textSub}
                  style={[styles.input, { color: theme.text, borderColor: theme.border, backgroundColor: theme.cardElevated }]}
                />
                <TextInput
                  value={company}
                  onChangeText={setCompany}
                  placeholder="Organización / Comunidad"
                  placeholderTextColor={theme.textSub}
                  style={[styles.input, { color: theme.text, borderColor: theme.border, backgroundColor: theme.cardElevated }]}
                />
                <View style={{ flexDirection: 'row', gap: 10 }}>
                  <Pressable
                    onPress={() => setEditing(false)}
                    style={[styles.btn, { flex: 1, backgroundColor: theme.cardElevated }]}
                  >
                    <Text style={{ color: theme.text, fontWeight: '700' }}>Cancelar</Text>
                  </Pressable>
                  <Pressable
                    onPress={handleSaveProfile}
                    disabled={saving}
                    style={[styles.btn, { flex: 1, backgroundColor: theme.accent }]}
                  >
                    <Text style={{ color: '#FFFFFF', fontWeight: '800' }}>{saving ? 'Guardando...' : 'Guardar'}</Text>
                  </Pressable>
                </View>
              </View>
            ) : (
              <Pressable
                onPress={() => {
                  setFullName(resolveDisplayName(user));
                  setCompany(user.user_metadata?.company ?? '');
                  setEditing(true);
                }}
                style={[styles.btn, { backgroundColor: theme.cardElevated, marginTop: 12 }]}
              >
                <Text style={{ color: theme.accent, fontWeight: '800' }}>Editar Perfil CS ID</Text>
              </Pressable>
            )}
          </>
        ) : (
          <>
            <Text style={[styles.nameText, { color: theme.text }]}>Identidad Universal CS ID</Text>
            <Text style={{ color: theme.textSub, textAlign: 'center', marginTop: 4 }}>
              Inicia sesión para publicar en Forkar, sincronizar tus Puntos Eco y conectar con el ecosistema CS.
            </Text>
            <Pressable
              onPress={onRequireLogin}
              style={[styles.btn, { backgroundColor: theme.accent, marginTop: 14, alignSelf: 'stretch' }]}
            >
              <Text style={{ color: '#FFFFFF', fontWeight: '800' }}>Iniciar Sesión / Registrarse</Text>
            </Pressable>
          </>
        )}
      </View>

      {/* Ecosistema CS */}
      <View style={[styles.card, { backgroundColor: theme.card, borderColor: theme.border }]}>
        <Text style={[styles.sectionTitle, { color: theme.textSub }]}>ECOSISTEMA COKI STUDIOS</Text>
        <Pressable onPress={handleOpenCSMS} style={styles.rowItem}>
          <View style={{ flex: 1 }}>
            <Text style={{ color: theme.text, fontWeight: '800', fontSize: 15 }}>Abrir CSMS</Text>
            <Text style={{ color: theme.textSub, fontSize: 12 }}>
              App independiente de mensajería con cifrado por hardware E2EE
            </Text>
          </View>
          <Text style={{ color: theme.accent, fontWeight: '800' }}>Abrir →</Text>
        </Pressable>
      </View>

      {/* Privacidad y Cuenta */}
      <View style={[styles.card, { backgroundColor: theme.card, borderColor: theme.border }]}>
        <Text style={[styles.sectionTitle, { color: theme.textSub }]}>PRIVACIDAD Y LEGAL</Text>
        <Pressable onPress={() => Linking.openURL(LEGAL_URLS.privacy)} style={styles.rowItem}>
          <Text style={{ color: theme.text, fontWeight: '600' }}>Política de Privacidad</Text>
          <Text style={{ color: theme.textSub }}>↗</Text>
        </Pressable>
        <Pressable onPress={() => Linking.openURL(LEGAL_URLS.terms)} style={styles.rowItem}>
          <Text style={{ color: theme.text, fontWeight: '600' }}>Términos de Uso</Text>
          <Text style={{ color: theme.textSub }}>↗</Text>
        </Pressable>

        {user ? (
          <>
            <Pressable
              onPress={async () => {
                await supabase.signOut();
                onUserChanged(null);
              }}
              style={styles.rowItem}
            >
              <Text style={{ color: theme.warning, fontWeight: '800' }}>Cerrar Sesión</Text>
            </Pressable>

            <Pressable onPress={handleDeleteAccount} style={styles.rowItem}>
              <Text style={{ color: theme.danger, fontWeight: '800' }}>Eliminar Cuenta Permanentemente</Text>
            </Pressable>
          </>
        ) : null}
      </View>
    </ScrollView>
  );
};

const styles = StyleSheet.create({
  container: { flex: 1 },
  content: { padding: 16, gap: 16 },
  card: { padding: 20, borderRadius: 18, borderWidth: 1, gap: 6 },
  nameText: { fontSize: 20, fontWeight: '900', marginTop: 8 },
  editForm: { alignSelf: 'stretch', gap: 10, marginTop: 12 },
  input: { borderWidth: 1, borderRadius: 12, paddingHorizontal: 14, paddingVertical: 11, fontSize: 14 },
  btn: { paddingHorizontal: 18, paddingVertical: 12, borderRadius: 12, alignItems: 'center' },
  sectionTitle: { fontSize: 11, fontWeight: '900', letterSpacing: 1.1, marginBottom: 4 },
  rowItem: {
    flexDirection: 'row',
    alignItems: 'center',
    justifyContent: 'space-between',
    paddingVertical: 10,
  },
});
