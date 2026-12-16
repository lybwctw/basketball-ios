import { useEffect, useState } from 'react';
import { AppState, Linking, Pressable, StyleSheet, Text, View } from 'react-native';
import { CameraView, useCameraPermissions } from 'expo-camera';
import { requireNativeView, requireOptionalNativeModule } from 'expo';

const Detector = requireOptionalNativeModule('YoloCamera') && requireNativeView('YoloCamera');
const Preview = Detector || CameraView;

export default function App() {
  const [permission, requestPermission, refreshPermission] = useCameraPermissions();
  const [active, setActive] = useState(AppState.currentState === 'active');
  const [facing, setFacing] = useState('back');
  const [error, setError] = useState('');

  useEffect(() => {
    const subscription = AppState.addEventListener('change', state => {
      setActive(state === 'active');
      if (state === 'active') refreshPermission();
    });
    return () => subscription.remove();
  }, [refreshPermission]);

  if (!active || !permission) return <View style={styles.screen} />;

  if (!permission.granted) {
    return (
      <View style={styles.screen}>
        <Text style={styles.text}>允许访问相机以查看实时画面</Text>
        <Pressable style={styles.button} onPress={() =>
          permission.canAskAgain ? requestPermission() : Linking.openSettings()
        }>
          <Text style={styles.text}>{permission.canAskAgain ? '开启相机' : '打开设置'}</Text>
        </Pressable>
      </View>
    );
  }

  return (
    <View style={styles.screen}>
      {error ? (
        <Pressable style={styles.button} onPress={() => setError('')}>
          <Text style={styles.text}>{error} · 点击重试</Text>
        </Pressable>
      ) : (
        <>
          <Preview key={Detector ? facing : 'expo'} style={StyleSheet.absoluteFill} facing={facing}
            onMountError={event => setError(event.nativeEvent?.message || event.message || '相机启动失败')} />
          {!Detector && <Text style={styles.notice}>仅预览 · YOLO 检测需要安装原生版</Text>}
          <Pressable accessibilityRole="button" accessibilityLabel="切换前后摄像头"
            style={[styles.button, styles.flip]}
            onPress={() => setFacing(current => current === 'back' ? 'front' : 'back')}>
            <Text style={styles.text}>↻  翻转</Text>
          </Pressable>
        </>
      )}
    </View>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: '#000', alignItems: 'center', justifyContent: 'center', gap: 20 },
  button: { backgroundColor: '#222c', paddingVertical: 15, paddingHorizontal: 24, borderRadius: 30 },
  flip: { position: 'absolute', bottom: 56 },
  notice: { position: 'absolute', top: 70, color: 'white', backgroundColor: '#111b', padding: 8 },
  text: { color: 'white', fontSize: 18, fontWeight: '600' },
});
