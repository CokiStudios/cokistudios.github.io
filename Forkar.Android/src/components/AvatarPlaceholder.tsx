import React from 'react';
import { View, Text, Image, StyleSheet } from 'react-native';
import { computeInitials } from '../types';

interface AvatarProps {
  name?: string | null;
  avatarUrl?: string | null;
  size?: number;
  accentColor?: string;
}

export const AvatarPlaceholder: React.FC<AvatarProps> = ({
  name,
  avatarUrl,
  size = 40,
  accentColor = '#6366F1',
}) => {
  if (avatarUrl && avatarUrl.startsWith('http')) {
    return (
      <Image
        source={{ uri: avatarUrl }}
        style={{
          width: size,
          height: size,
          borderRadius: size / 2,
          backgroundColor: accentColor,
        }}
      />
    );
  }

  return (
    <View
      style={[
        styles.circle,
        {
          width: size,
          height: size,
          borderRadius: size / 2,
          backgroundColor: accentColor,
        },
      ]}
    >
      <Text style={[styles.initials, { fontSize: Math.round(size * 0.38) }]}>
        {computeInitials(name)}
      </Text>
    </View>
  );
};

const styles = StyleSheet.create({
  circle: {
    alignItems: 'center',
    justifyContent: 'center',
  },
  initials: {
    color: '#FFFFFF',
    fontWeight: '800',
  },
});
