import { ColorSchemeName } from 'react-native';

export interface ForkarPalette {
  isDark: boolean;
  bg: string;
  card: string;
  cardElevated: string;
  border: string;
  text: string;
  textSub: string;
  accent: string;
  emerald: string;
  danger: string;
  warning: string;
}

export function getTheme(scheme: ColorSchemeName): ForkarPalette {
  const isDark = scheme !== 'light';
  if (isDark) {
    return {
      isDark: true,
      bg: '#090D16',
      card: '#111827',
      cardElevated: '#1A2336',
      border: '#253047',
      text: '#F8FAFC',
      textSub: '#94A3B8',
      accent: '#6366F1',
      emerald: '#10B981',
      danger: '#EF4444',
      warning: '#F59E0B',
    };
  }
  return {
    isDark: false,
    bg: '#F8FAFC',
    card: '#FFFFFF',
    cardElevated: '#F1F5F9',
    border: '#E2E8F0',
    text: '#0F172A',
    textSub: '#475569',
    accent: '#4F46E5',
    emerald: '#059669',
    danger: '#DC2626',
    warning: '#D97706',
  };
}
