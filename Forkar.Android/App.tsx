import React, { useEffect, useState } from 'react';
import {
  Alert,
  Modal,
  Pressable,
  StyleSheet,
  Text,
  TextInput,
  useColorScheme,
  useWindowDimensions,
  View,
} from 'react-native';
import { StatusBar } from 'expo-status-bar';
import { SafeAreaProvider, SafeAreaView } from 'react-native-safe-area-context';
import { EcoHubScreen } from './src/screens/EcoHubScreen';
import { HomeScreen } from './src/screens/HomeScreen';
import { ProfileScreen } from './src/screens/ProfileScreen';
import { supabase } from './src/services/supabase';
import { getTheme } from './src/theme';
import { SupabaseUser } from './src/types';

type TabKey = 'home' | 'eco' | 'profile';

export default function App() {
  const colorScheme = useColorScheme();
  const theme = getTheme(colorScheme);
  const { width } = useWindowDimensions();
  const isExpandedLayout = width >= 720;

  const [activeTab, setActiveTab] = useState<TabKey>('home');
  const [user, setUser] = useState<SupabaseUser | null>(null);

  // Auth Modal State
  const [authVisible, setAuthVisible] = useState<boolean>(false);
  const [isRegisterMode, setIsRegisterMode] = useState<boolean>(false);
  const [email, setEmail] = useState<string>('');
  const [password, setPassword] = useState<string>('');
  const [fullName, setFullName] = useState<string>('');
  const [authBusy, setAuthBusy] = useState<boolean>(false);

  useEffect(() => {
    supabase.restoreSession().then((restored) => {
      if (restored) setUser(restored);
    });
  }, []);

  const handleAuthSubmit = async () => {
    if (!email.trim() || !password) {
      Alert.alert('CS ID', 'Ingresa tu correo y contraseña.');
      return;
    }
    setAuthBusy(true);
    try {
      if (isRegisterMode) {
        const created = await supabase.signUp(email, password, fullName || email.split('@')[0]);
        if (created) setUser(created);
        Alert.alert('Bienvenido a Forkar', 'Tu cuenta CS ID está lista.');
      } else {
        const logged = await supabase.signIn(email, password);
        setUser(logged);
      }
      setAuthVisible(false);
      setPassword('');
    } catch (err: any) {
      Alert.alert('CS ID', err?.message || 'Error de autenticación');
    } finally {
      setAuthBusy(false);
    }
  };

  const handlePasswordRecovery = async () => {
    if (!email.trim()) {
      Alert.alert('Recuperar contraseña', 'Escribe primero tu correo electrónico.');
      return;
    }
    try {
      await supabase.sendPasswordReset(email);
      Alert.alert('Correo enviado', 'Revisa tu bandeja para restablecer tu contraseña de CS ID.');
    } catch (err: any) {
      Alert.alert('Error', err?.message || 'No se pudo enviar el correo');
    }
  };

  const renderContent = () => {
    if (activeTab === 'eco') {
      return <EcoHubScreen theme={theme} user={user} />;
    }
    if (activeTab === 'profile') {
      return (
        <ProfileScreen
          theme={theme}
          user={user}
          onUserChanged={setUser}
          onRequireLogin={() => setAuthVisible(true)}
        />
      );
    }
    return <HomeScreen theme={theme} user={user} onRequireLogin={() => setAuthVisible(true)} />;
  };

  const tabs: Array<{ key: TabKey; label: string; symbol: string }> = [
    { key: 'home', label: 'Inicio', symbol: '⌂' },
    { key: 'eco', label: 'Eco Hub', symbol: '✦' },
    { key: 'profile', label: 'Mi Perfil', symbol: '●' },
  ];

  return (
    <SafeAreaProvider>
      <SafeAreaView style={[styles.root, { backgroundColor: theme.bg }]} edges={['top', 'left', 'right', 'bottom']}>
        <StatusBar style={theme.isDark ? 'light' : 'dark'} />

        <View style={[styles.bodyWrap, { flexDirection: isExpandedLayout ? 'row' : 'column' }]}>
          {isExpandedLayout ? (
            <View style={[styles.sideRail, { backgroundColor: theme.card, borderRightColor: theme.border }]}>
              <Text style={[styles.railBrand, { color: theme.accent }]}>FORKAR</Text>
              {tabs.map((t) => {
                const selected = activeTab === t.key;
                return (
                  <Pressable
                    key={t.key}
                    onPress={() => setActiveTab(t.key)}
                    style={[
                      styles.railItem,
                      { backgroundColor: selected ? theme.cardElevated : 'transparent' },
                    ]}
                  >
                    <Text style={{ color: selected ? theme.accent : theme.textSub, fontWeight: '800' }}>
                      {t.symbol}  {t.label}
                    </Text>
                  </Pressable>
                );
              })}
            </View>
          ) : null}

          <View style={styles.mainPane}>{renderContent()}</View>

          {!isExpandedLayout ? (
            <View style={[styles.bottomBar, { backgroundColor: theme.card, borderTopColor: theme.border }]}>
              {tabs.map((t) => {
                const selected = activeTab === t.key;
                return (
                  <Pressable key={t.key} onPress={() => setActiveTab(t.key)} style={styles.tabBtn}>
                    <Text style={{ color: selected ? theme.accent : theme.textSub, fontSize: 16, fontWeight: '900' }}>
                      {t.symbol}
                    </Text>
                    <Text
                      style={{
                        color: selected ? theme.accent : theme.textSub,
                        fontSize: 11,
                        fontWeight: selected ? '800' : '600',
                      }}
                    >
                      {t.label}
                    </Text>
                  </Pressable>
                );
              })}
            </View>
          ) : null}
        </View>

        {/* CS ID Login / Register Modal */}
        <Modal visible={authVisible} animationType="slide" presentationStyle="pageSheet" onRequestClose={() => setAuthVisible(false)}>
          <SafeAreaView style={[styles.authContainer, { backgroundColor: theme.bg }]}>
            <View style={styles.authHeader}>
              <Pressable onPress={() => setAuthVisible(false)}>
                <Text style={{ color: theme.textSub, fontWeight: '700' }}>Cerrar</Text>
              </Pressable>
            </View>

            <View style={styles.authForm}>
              <Text style={[styles.authTag, { color: theme.accent }]}>COKI STUDIOS ID</Text>
              <Text style={[styles.authTitle, { color: theme.text }]}>
                {isRegisterMode ? 'Crear cuenta CS ID' : 'Iniciar sesión en Forkar'}
              </Text>

              {isRegisterMode ? (
                <TextInput
                  value={fullName}
                  onChangeText={setFullName}
                  placeholder="Tu nombre"
                  placeholderTextColor={theme.textSub}
                  style={[styles.input, { backgroundColor: theme.card, borderColor: theme.border, color: theme.text }]}
                />
              ) : null}

              <TextInput
                value={email}
                onChangeText={setEmail}
                placeholder="Correo electrónico"
                placeholderTextColor={theme.textSub}
                keyboardType="email-address"
                autoCapitalize="none"
                style={[styles.input, { backgroundColor: theme.card, borderColor: theme.border, color: theme.text }]}
              />

              <TextInput
                value={password}
                onChangeText={setPassword}
                placeholder="Contraseña"
                placeholderTextColor={theme.textSub}
                secureTextEntry
                style={[styles.input, { backgroundColor: theme.card, borderColor: theme.border, color: theme.text }]}
              />

              <Pressable
                onPress={handleAuthSubmit}
                disabled={authBusy}
                style={[styles.submitBtn, { backgroundColor: theme.accent }]}
              >
                <Text style={{ color: '#FFFFFF', fontWeight: '800', fontSize: 15 }}>
                  {authBusy ? 'Conectando...' : isRegisterMode ? 'Registrarme' : 'Entrar'}
                </Text>
              </Pressable>

              {!isRegisterMode ? (
                <Pressable onPress={handlePasswordRecovery} style={{ alignItems: 'center', marginTop: 6 }}>
                  <Text style={{ color: theme.textSub, fontSize: 13 }}>¿Olvidaste tu contraseña?</Text>
                </Pressable>
              ) : null}

              <Pressable
                onPress={() => setIsRegisterMode((prev) => !prev)}
                style={{ alignItems: 'center', marginTop: 12 }}
              >
                <Text style={{ color: theme.accent, fontWeight: '700' }}>
                  {isRegisterMode ? '¿Ya tienes cuenta? Inicia sesión' : '¿No tienes CS ID? Crear cuenta'}
                </Text>
              </Pressable>
            </View>
          </SafeAreaView>
        </Modal>
      </SafeAreaView>
    </SafeAreaProvider>
  );
}

const styles = StyleSheet.create({
  root: { flex: 1 },
  bodyWrap: { flex: 1 },
  mainPane: { flex: 1 },
  sideRail: {
    width: 210,
    padding: 16,
    borderRightWidth: 1,
    gap: 8,
  },
  railBrand: { fontSize: 14, fontWeight: '900', letterSpacing: 1.5, marginBottom: 12 },
  railItem: { paddingVertical: 12, paddingHorizontal: 12, borderRadius: 12 },
  bottomBar: {
    flexDirection: 'row',
    borderTopWidth: 1,
    paddingVertical: 10,
  },
  tabBtn: { flex: 1, alignItems: 'center', justifyContent: 'center', gap: 2 },
  authContainer: { flex: 1, padding: 20 },
  authHeader: { flexDirection: 'row', justifyContent: 'flex-end' },
  authForm: { flex: 1, justifyContent: 'center', maxWidth: 440, width: '100%', alignSelf: 'center', gap: 12 },
  authTag: { fontSize: 11, fontWeight: '900', letterSpacing: 1.4 },
  authTitle: { fontSize: 24, fontWeight: '900', marginBottom: 6 },
  input: { borderWidth: 1, borderRadius: 12, paddingHorizontal: 14, paddingVertical: 13, fontSize: 15 },
  submitBtn: { paddingVertical: 14, borderRadius: 12, alignItems: 'center', marginTop: 4 },
});
