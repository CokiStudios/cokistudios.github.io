import React, { useCallback, useEffect, useState } from 'react';
import {
  Alert,
  Modal,
  Pressable,
  ScrollView,
  StyleSheet,
  Text,
  View,
} from 'react-native';
import { CameraView, useCameraPermissions } from 'expo-camera';
import * as Haptics from 'expo-haptics';
import { supabase } from '../services/supabase';
import { ForkarPalette } from '../theme';
import { EcoImpactSummary, resolveDisplayName, SupabaseUser } from '../types';

const CHALLENGES = [
  { id: 'bike', title: 'Transporte Sostenible', desc: 'Usa bici o camina (+1.5 kg CO₂)', co2: 1.5, pts: 30 },
  { id: 'recycle', title: 'Separación de Residuos', desc: 'Usa un punto verde municipal (+2.0 kg CO₂)', co2: 2.0, pts: 40 },
  { id: 'raee', title: 'Reciclaje RAEE', desc: 'Entrega de electrónicos en desuso (+3.5 kg CO₂)', co2: 3.5, pts: 70 },
  { id: 'trees', title: 'Siembra & Cuidado Verde', desc: 'Participa en jornadas ambientales (+5.0 kg CO₂)', co2: 5.0, pts: 100 },
];

const REWARDS = [
  { id: 'coffee', title: 'Café Orgánico Local', desc: 'Canjeable en cafeterías aliadas', cost: 150 },
  { id: 'seeds', title: 'Kit de Semillas Nativas', desc: 'Especies nativas para reforestación', cost: 250 },
];

interface EcoProps {
  theme: ForkarPalette;
  user: SupabaseUser | null;
}

export const EcoHubScreen: React.FC<EcoProps> = ({ theme, user }) => {
  const [impact, setImpact] = useState<EcoImpactSummary>({ co2Saved: 0, ecoPoints: 0 });
  const [scannerOpen, setScannerOpen] = useState<boolean>(false);
  const [showBadgeModal, setShowBadgeModal] = useState<boolean>(false);
  const [permission, requestPermission] = useCameraPermissions();
  const [scannedLock, setScannedLock] = useState<boolean>(false);

  const refreshImpact = useCallback(async () => {
    const summary = await supabase.loadEcoImpact();
    setImpact(summary);
  }, []);

  useEffect(() => {
    refreshImpact();
  }, [refreshImpact, user]);

  const getLevel = (pts: number) => {
    if (pts >= 500) return 'Nivel Campeón Eco';
    if (pts >= 200) return 'Nivel Avanzado';
    if (pts >= 100) return 'Nivel Pro';
    return 'Nivel Sostenible';
  };

  const handleCompleteAction = async (co2: number, pts: number, label: string) => {
    const next = await supabase.recordEcoAction(co2, pts, label);
    setImpact(next);
    Haptics.notificationAsync(Haptics.NotificationFeedbackType.Success);
    Alert.alert('Impacto Registrado', `Sumaste +${pts} Puntos Eco y ahorraste +${co2.toFixed(1)} kg de CO₂.`);
  };

  const handleRedeem = async (cost: number, title: string) => {
    if (impact.ecoPoints < cost) {
      Alert.alert('Puntos insuficientes', `Necesitas ${cost} pts para canjear ${title}.`);
      return;
    }
    const next = await supabase.recordEcoAction(0, -cost, `redeem:${title}`);
    setImpact(next);
    Haptics.notificationAsync(Haptics.NotificationFeedbackType.Success);
    Alert.alert('Recompensa Canjeada', `Has canjeado "${title}". Muestra tu credencial Eco en el punto aliado.`);
  };

  const handleOpenScanner = async () => {
    if (!permission?.granted) {
      const res = await requestPermission();
      if (!res.granted) {
        Alert.alert('Permiso de cámara', 'Habilita la cámara para escanear códigos QR de Puntos Verdes.');
        return;
      }
    }
    setScannedLock(false);
    setScannerOpen(true);
  };

  const onBarcodeScanned = async ({ data }: { data: string }) => {
    if (scannedLock) return;
    setScannedLock(true);
    setScannerOpen(false);
    if (data.toLowerCase().includes('forkar') || data.toLowerCase().includes('eco')) {
      await handleCompleteAction(2.5, 50, `qr:${data.slice(0, 48)}`);
    } else {
      Alert.alert('Código leído', `Estación detectada: ${data}`);
    }
  };

  return (
    <View style={[styles.container, { backgroundColor: theme.bg }]}>
      <ScrollView contentContainerStyle={styles.scrollContent}>
        {/* Hero Card */}
        <View style={[styles.heroCard, { backgroundColor: theme.card, borderColor: theme.emerald }]}>
          <Text style={[styles.heroTag, { color: theme.emerald }]}>FORKAR ECO HUB</Text>
          <Text style={[styles.co2Value, { color: theme.text }]}>{impact.co2Saved.toFixed(1)} kg</Text>
          <Text style={{ color: theme.textSub, fontWeight: '600' }}>CO₂ Ahorrado • Monitoreo Real</Text>

          <View style={styles.metricsRow}>
            <Text style={[styles.metricPill, { color: theme.warning }]}>★ {impact.ecoPoints} Puntos Eco</Text>
            <Text style={[styles.metricPill, { color: theme.emerald }]}>● {getLevel(impact.ecoPoints)}</Text>
          </View>

          <View style={styles.actionsRow}>
            <Pressable
              onPress={handleOpenScanner}
              style={[styles.primaryEcoBtn, { backgroundColor: theme.emerald }]}
            >
              <Text style={styles.primaryEcoBtnText}>Escanear QR Eco</Text>
            </Pressable>
            <Pressable
              onPress={() => setShowBadgeModal(true)}
              style={[styles.secondaryEcoBtn, { borderColor: theme.emerald, backgroundColor: theme.cardElevated }]}
            >
              <Text style={{ color: theme.emerald, fontWeight: '800' }}>Mi Credencial</Text>
            </Pressable>
          </View>
        </View>

        {/* Challenges */}
        <Text style={[styles.sectionLabel, { color: theme.textSub }]}>RETOS ECOLÓGICOS DIARIOS</Text>
        {CHALLENGES.map((ch) => (
          <View key={ch.id} style={[styles.itemCard, { backgroundColor: theme.card, borderColor: theme.border }]}>
            <View style={{ flex: 1 }}>
              <Text style={[styles.itemTitle, { color: theme.text }]}>{ch.title}</Text>
              <Text style={{ color: theme.textSub, fontSize: 13, marginTop: 2 }}>{ch.desc}</Text>
            </View>
            <Pressable
              onPress={() => handleCompleteAction(ch.co2, ch.pts, ch.id)}
              style={[styles.claimBtn, { backgroundColor: theme.emerald }]}
            >
              <Text style={{ color: '#FFFFFF', fontWeight: '800', fontSize: 12 }}>+{ch.pts} pts</Text>
            </Pressable>
          </View>
        ))}

        {/* Rewards */}
        <Text style={[styles.sectionLabel, { color: theme.textSub }]}>TIENDA DE RECOMPENSAS ECO</Text>
        {REWARDS.map((rw) => (
          <View key={rw.id} style={[styles.itemCard, { backgroundColor: theme.card, borderColor: theme.border }]}>
            <View style={{ flex: 1 }}>
              <Text style={[styles.itemTitle, { color: theme.text }]}>{rw.title}</Text>
              <Text style={{ color: theme.textSub, fontSize: 13, marginTop: 2 }}>{rw.desc}</Text>
            </View>
            <Pressable
              onPress={() => handleRedeem(rw.cost, rw.title)}
              style={[
                styles.claimBtn,
                { backgroundColor: impact.ecoPoints >= rw.cost ? theme.accent : theme.cardElevated },
              ]}
            >
              <Text
                style={{
                  color: impact.ecoPoints >= rw.cost ? '#FFFFFF' : theme.textSub,
                  fontWeight: '800',
                  fontSize: 12,
                }}
              >
                {rw.cost} pts
              </Text>
            </Pressable>
          </View>
        ))}
      </ScrollView>

      {/* QR Scanner Modal */}
      <Modal visible={scannerOpen} animationType="slide" onRequestClose={() => setScannerOpen(false)}>
        <View style={styles.cameraModal}>
          <CameraView
            style={StyleSheet.absoluteFillObject}
            barcodeScannerSettings={{ barcodeTypes: ['qr'] }}
            onBarcodeScanned={onBarcodeScanned}
          />
          <View style={styles.cameraOverlay}>
            <Text style={styles.cameraTitle}>Escanea el QR de la Estación Eco</Text>
            <Pressable onPress={() => setScannerOpen(false)} style={styles.closeCameraBtn}>
              <Text style={{ color: '#FFFFFF', fontWeight: '800' }}>Cerrar Escáner</Text>
            </Pressable>
          </View>
        </View>
      </Modal>

      {/* Credencial Modal */}
      <Modal visible={showBadgeModal} transparent animationType="fade" onRequestClose={() => setShowBadgeModal(false)}>
        <View style={styles.badgeBackdrop}>
          <View style={[styles.badgeSheet, { backgroundColor: theme.card, borderColor: theme.border }]}>
            <Text style={[styles.heroTag, { color: theme.emerald }]}>CREDENCIAL FORKAR ECO</Text>
            <Text style={[styles.itemTitle, { color: theme.text, marginTop: 6 }]}>
              {user ? resolveDisplayName(user) : 'Miembro Invitado'}
            </Text>
            <Text style={{ color: theme.textSub, fontSize: 12, marginTop: 4 }}>
              {user?.id ? `CS-ECO:${user.id.slice(0, 8).toUpperCase()}` : 'Inicia sesión para vincular tu CS ID'}
            </Text>
            <Text style={{ color: theme.emerald, fontWeight: '800', marginTop: 12 }}>
              {impact.ecoPoints} pts • {impact.co2Saved.toFixed(1)} kg CO₂
            </Text>
            <Pressable
              onPress={() => setShowBadgeModal(false)}
              style={[styles.primaryEcoBtn, { backgroundColor: theme.accent, marginTop: 18, alignSelf: 'stretch' }]}
            >
              <Text style={styles.primaryEcoBtnText}>Listo</Text>
            </Pressable>
          </View>
        </View>
      </Modal>
    </View>
  );
};

const styles = StyleSheet.create({
  container: { flex: 1 },
  scrollContent: { padding: 16, gap: 14 },
  heroCard: {
    padding: 22,
    borderRadius: 20,
    borderWidth: 1.5,
    alignItems: 'center',
    gap: 6,
  },
  heroTag: { fontSize: 11, fontWeight: '900', letterSpacing: 1.4 },
  co2Value: { fontSize: 40, fontWeight: '900' },
  metricsRow: { flexDirection: 'row', flexWrap: 'wrap', gap: 14, marginTop: 6 },
  metricPill: { fontSize: 13, fontWeight: '800' },
  actionsRow: { flexDirection: 'row', gap: 10, marginTop: 14, alignSelf: 'stretch' },
  primaryEcoBtn: { flex: 1, paddingVertical: 13, borderRadius: 12, alignItems: 'center' },
  primaryEcoBtnText: { color: '#FFFFFF', fontWeight: '800', fontSize: 14 },
  secondaryEcoBtn: { flex: 1, paddingVertical: 13, borderRadius: 12, borderWidth: 1.5, alignItems: 'center' },
  sectionLabel: { fontSize: 11, fontWeight: '900', letterSpacing: 1.1, marginTop: 8 },
  itemCard: {
    flexDirection: 'row',
    alignItems: 'center',
    padding: 16,
    borderRadius: 16,
    borderWidth: 1,
    gap: 12,
  },
  itemTitle: { fontSize: 15, fontWeight: '800' },
  claimBtn: { paddingHorizontal: 14, paddingVertical: 10, borderRadius: 10 },
  cameraModal: { flex: 1, backgroundColor: '#000000' },
  cameraOverlay: {
    flex: 1,
    justifyContent: 'space-between',
    alignItems: 'center',
    paddingVertical: 56,
    paddingHorizontal: 24,
  },
  cameraTitle: {
    color: '#FFFFFF',
    fontSize: 16,
    fontWeight: '800',
    backgroundColor: 'rgba(0,0,0,0.65)',
    paddingHorizontal: 16,
    paddingVertical: 10,
    borderRadius: 12,
  },
  closeCameraBtn: {
    backgroundColor: 'rgba(239,68,68,0.9)',
    paddingHorizontal: 24,
    paddingVertical: 13,
    borderRadius: 14,
  },
  badgeBackdrop: {
    flex: 1,
    backgroundColor: 'rgba(0,0,0,0.6)',
    alignItems: 'center',
    justifyContent: 'center',
    padding: 24,
  },
  badgeSheet: {
    width: '100%',
    maxWidth: 380,
    padding: 24,
    borderRadius: 20,
    borderWidth: 1,
    alignItems: 'center',
  },
});
