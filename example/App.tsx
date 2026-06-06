import React, { useState } from "react";
import {
  Image,
  SafeAreaView,
  ScrollView,
  StyleSheet,
  Text,
  TouchableOpacity,
  View,
} from "react-native";
import { Video, ResizeMode } from "expo-av";
import * as ImagePicker from "expo-image-picker";
import * as DocumentPicker from "expo-document-picker";
import { createVideo } from "rn-av-binder";

type Status = "idle" | "encoding" | "done" | "error";

const basename = (uri: string): string => {
  const clean = uri.split("?")[0];
  const parts = clean.split("/");
  return decodeURIComponent(parts[parts.length - 1] || uri);
};

export default function App() {
  const [imageUri, setImageUri] = useState<string | null>(null);
  const [audioUri, setAudioUri] = useState<string | null>(null);
  const [outputUri, setOutputUri] = useState<string | null>(null);
  const [progress, setProgress] = useState<number>(0);
  const [status, setStatus] = useState<Status>("idle");
  const [errorMessage, setErrorMessage] = useState<string | null>(null);
  const [durationMs, setDurationMs] = useState<number | null>(null);

  const pickImage = async () => {
    const result = await ImagePicker.launchImageLibraryAsync({
      mediaTypes: "Images",
    });
    if (!result.canceled && result.assets.length > 0) {
      setImageUri(result.assets[0].uri);
    }
  };

  const pickAudio = async () => {
    const result = await DocumentPicker.getDocumentAsync({ type: "audio/*" });
    if (!result.canceled && result.assets.length > 0) {
      setAudioUri(result.assets[0].uri);
    }
  };

  const onCreate = async () => {
    if (!imageUri || !audioUri) return;
    setStatus("encoding");
    setProgress(0);
    setOutputUri(null);
    setErrorMessage(null);
    try {
      const result = await createVideo({ imageUri, audioUri }, ({ progress }) =>
        setProgress(progress),
      );
      setOutputUri(result.uri);
      setDurationMs(result.durationMs);
      setStatus("done");
    } catch (err: any) {
      setErrorMessage(err?.message ?? String(err));
      setStatus("error");
    }
  };

  const createDisabled = !imageUri || !audioUri || status === "encoding";

  return (
    <SafeAreaView style={styles.safe}>
      <ScrollView contentContainerStyle={styles.container}>
        {/* Header */}
        <Text style={styles.title}>Image + Audio → MP4</Text>

        {/* Image picker */}
        <TouchableOpacity style={styles.button} onPress={pickImage}>
          <Text style={styles.buttonText}>Pick Image</Text>
        </TouchableOpacity>
        {imageUri && (
          <View style={styles.previewBlock}>
            <Image
              source={{ uri: imageUri }}
              style={styles.imagePreview}
              resizeMode="contain"
            />
            <Text style={styles.filename}>{basename(imageUri)}</Text>
          </View>
        )}

        {/* Audio picker */}
        <TouchableOpacity style={styles.button} onPress={pickAudio}>
          <Text style={styles.buttonText}>Pick Audio</Text>
        </TouchableOpacity>
        {audioUri && <Text style={styles.filename}>{basename(audioUri)}</Text>}

        {/* Create Video button */}
        <TouchableOpacity
          style={[styles.button, styles.createButton, createDisabled && styles.disabled]}
          onPress={onCreate}
          disabled={createDisabled}
        >
          <Text style={styles.buttonText}>Create Video</Text>
        </TouchableOpacity>

        {/* Progress bar */}
        {status === "encoding" && (
          <View style={styles.progressBlock}>
            <Text style={styles.progressLabel}>
              Encoding… {Math.round(progress * 100)}%
            </Text>
            <View style={styles.progressTrack}>
              <View style={[styles.progressFill, { width: `${progress * 100}%` }]} />
            </View>
          </View>
        )}

        {/* Result section */}
        {status === "done" && outputUri && (
          <View style={styles.resultBlock}>
            <Video
              source={{ uri: outputUri }}
              style={styles.video}
              useNativeControls
              resizeMode={ResizeMode.CONTAIN}
              shouldPlay
            />
            {durationMs != null && (
              <Text style={styles.duration}>
                Duration: {(durationMs / 1000).toFixed(1)}s
              </Text>
            )}
            <Text style={styles.path} selectable>
              {outputUri}
            </Text>
          </View>
        )}

        {/* Error section */}
        {status === "error" && errorMessage && (
          <Text style={styles.error}>{errorMessage}</Text>
        )}
      </ScrollView>
    </SafeAreaView>
  );
}

const styles = StyleSheet.create({
  safe: { flex: 1, backgroundColor: "#fff" },
  container: { padding: 20, gap: 12 },
  title: { fontSize: 22, fontWeight: "700", textAlign: "center", marginBottom: 8 },
  button: {
    backgroundColor: "#e6e6e6",
    paddingVertical: 12,
    borderRadius: 8,
    alignItems: "center",
  },
  createButton: { backgroundColor: "#2f6fed", marginTop: 8 },
  buttonText: { fontSize: 16, fontWeight: "600", color: "#111" },
  disabled: { opacity: 0.4 },
  previewBlock: { gap: 6 },
  imagePreview: { width: "100%", height: 200, backgroundColor: "#f2f2f2", borderRadius: 8 },
  filename: { fontSize: 13, color: "#555", textAlign: "center" },
  progressBlock: { gap: 6, marginTop: 8 },
  progressLabel: { fontSize: 14, color: "#333" },
  progressTrack: {
    width: "100%",
    height: 8,
    backgroundColor: "#ddd",
    borderRadius: 4,
    overflow: "hidden",
  },
  progressFill: { height: 8, backgroundColor: "#2f6fed", borderRadius: 4 },
  resultBlock: { gap: 8, marginTop: 8 },
  video: { width: "100%", height: 300, backgroundColor: "#000", borderRadius: 8 },
  duration: { fontSize: 15, fontWeight: "600", color: "#111" },
  path: { fontSize: 12, fontFamily: "Courier", color: "#666" },
  error: { color: "#c0392b", fontSize: 14, marginTop: 8 },
});
