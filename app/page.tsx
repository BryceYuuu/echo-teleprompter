"use client";

import { useCallback, useEffect, useMemo, useRef, useState } from "react";

const DEFAULT_SCRIPT = `大家好，今天想和你分享一个让我重新理解创作的小发现。

我们总以为，好的表达来自完美的准备。但真正打动人的，往往是你看着镜头时，那一刻真实的情绪。

所以，不必急着把每一个字都说对。慢一点，呼吸一下，把镜头当作一个正在认真听你说话的朋友。

当工具不再打断思路，表达就会自然发生。这也是我们设计这款提词器的原因：它听见你的声音，也跟得上你的节奏。

现在，专注于你真正想说的话。剩下的，交给它。`;

type Screen = "prompter" | "editor" | "library";
type SpeechResultLike = {
  isFinal: boolean;
  length: number;
  [index: number]: { transcript: string };
};
type SpeechEventLike = {
  results: { length: number; [index: number]: SpeechResultLike };
};
type SpeechRecognitionLike = {
  lang: string;
  continuous: boolean;
  interimResults: boolean;
  onresult: ((event: SpeechEventLike) => void) | null;
  onerror: (() => void) | null;
  onend: (() => void) | null;
  start: () => void;
  stop: () => void;
};
type SpeechRecognitionConstructor = new () => SpeechRecognitionLike;

function normalizeText(value: string) {
  return value.replace(/[\s，。！？、；：“”‘’（）,.!?;:'"()]/g, "").toLowerCase();
}

function matchScore(spoken: string, target: string) {
  const probe = normalizeText(spoken).slice(-18);
  const source = normalizeText(target);
  if (!probe || !source) return 0;
  if (source.includes(probe) || probe.includes(source.slice(0, Math.min(12, source.length)))) return 1;

  const probePairs = new Set<string>();
  for (let index = 0; index < probe.length - 1; index += 1) {
    probePairs.add(probe.slice(index, index + 2));
  }
  let hits = 0;
  probePairs.forEach((pair) => {
    if (source.includes(pair)) hits += 1;
  });
  return probePairs.size ? hits / probePairs.size : 0;
}

function formatTime(seconds: number) {
  const minutes = Math.floor(seconds / 60).toString().padStart(2, "0");
  const rest = (seconds % 60).toString().padStart(2, "0");
  return `${minutes}:${rest}`;
}

export default function Home() {
  const [screen, setScreen] = useState<Screen>("prompter");
  const [script, setScript] = useState(DEFAULT_SCRIPT);
  const [draft, setDraft] = useState(DEFAULT_SCRIPT);
  const [currentIndex, setCurrentIndex] = useState(1);
  const [fontSize, setFontSize] = useState(34);
  const [overlayOpacity, setOverlayOpacity] = useState(62);
  const [mirrorText, setMirrorText] = useState(false);
  const [showSettings, setShowSettings] = useState(false);
  const [showScriptPanel, setShowScriptPanel] = useState(false);
  const [cameraReady, setCameraReady] = useState(false);
  const [cameraError, setCameraError] = useState("");
  const [facingMode, setFacingMode] = useState<"user" | "environment">("user");
  const [isRecording, setIsRecording] = useState(false);
  const [recordingSeconds, setRecordingSeconds] = useState(0);
  const [countdown, setCountdown] = useState<number | null>(null);
  const [isListening, setIsListening] = useState(false);
  const [demoFollowing, setDemoFollowing] = useState(false);
  const [recognizedText, setRecognizedText] = useState("");
  const [toast, setToast] = useState("");

  const videoRef = useRef<HTMLVideoElement>(null);
  const streamRef = useRef<MediaStream | null>(null);
  const recorderRef = useRef<MediaRecorder | null>(null);
  const chunksRef = useRef<Blob[]>([]);
  const recognitionRef = useRef<SpeechRecognitionLike | null>(null);
  const lineRefs = useRef<Array<HTMLParagraphElement | null>>([]);

  const segments = useMemo(
    () => script.split(/\n+/).map((line) => line.trim()).filter(Boolean),
    [script],
  );
  const characterCount = normalizeText(script).length;
  const progress = segments.length > 1 ? currentIndex / (segments.length - 1) : 0;

  useEffect(() => {
    const saved = window.localStorage.getItem("echo-script");
    if (saved) {
      setScript(saved);
      setDraft(saved);
    }
  }, []);

  useEffect(() => {
    lineRefs.current[currentIndex]?.scrollIntoView({ behavior: "smooth", block: "center" });
  }, [currentIndex]);

  useEffect(() => {
    if (!isRecording) return;
    const timer = window.setInterval(() => setRecordingSeconds((value) => value + 1), 1000);
    return () => window.clearInterval(timer);
  }, [isRecording]);

  useEffect(() => {
    if (!demoFollowing) return;
    const timer = window.setInterval(() => {
      setCurrentIndex((value) => {
        if (value >= segments.length - 1) {
          setDemoFollowing(false);
          return value;
        }
        return value + 1;
      });
    }, 2800);
    return () => window.clearInterval(timer);
  }, [demoFollowing, segments.length]);

  useEffect(() => {
    if (!toast) return;
    const timer = window.setTimeout(() => setToast(""), 2600);
    return () => window.clearTimeout(timer);
  }, [toast]);

  useEffect(() => {
    return () => {
      streamRef.current?.getTracks().forEach((track) => track.stop());
      recognitionRef.current?.stop();
    };
  }, []);

  const startCamera = useCallback(async (mode = facingMode) => {
    if (!navigator.mediaDevices?.getUserMedia) {
      setCameraError("当前浏览器不支持摄像头预览");
      return null;
    }
    try {
      streamRef.current?.getTracks().forEach((track) => track.stop());
      const stream = await navigator.mediaDevices.getUserMedia({
        video: { facingMode: mode, width: { ideal: 1080 }, height: { ideal: 1920 } },
        audio: true,
      });
      streamRef.current = stream;
      if (videoRef.current) {
        videoRef.current.srcObject = stream;
        await videoRef.current.play();
      }
      setCameraReady(true);
      setCameraError("");
      return stream;
    } catch {
      setCameraError("请允许摄像头与麦克风权限后重试");
      return null;
    }
  }, [facingMode]);

  const switchCamera = async () => {
    const nextMode = facingMode === "user" ? "environment" : "user";
    setFacingMode(nextMode);
    if (cameraReady) await startCamera(nextMode);
  };

  const updateFromSpeech = useCallback((spoken: string) => {
    setRecognizedText(spoken);
    setCurrentIndex((activeIndex) => {
      let bestIndex = activeIndex;
      let bestScore = 0;
      for (let index = activeIndex; index < Math.min(segments.length, activeIndex + 4); index += 1) {
        const score = matchScore(spoken, segments[index]);
        if (score > bestScore) {
          bestScore = score;
          bestIndex = index;
        }
      }
      return bestScore >= 0.34 && bestIndex >= activeIndex ? bestIndex : activeIndex;
    });
  }, [segments]);

  const stopListening = useCallback(() => {
    recognitionRef.current?.stop();
    recognitionRef.current = null;
    setIsListening(false);
  }, []);

  const startListening = useCallback(() => {
    const speechWindow = window as Window & {
      SpeechRecognition?: SpeechRecognitionConstructor;
      webkitSpeechRecognition?: SpeechRecognitionConstructor;
    };
    const Recognition = speechWindow.SpeechRecognition ?? speechWindow.webkitSpeechRecognition;
    if (!Recognition) {
      setDemoFollowing(true);
      setIsListening(true);
      setToast("已进入演示跟随模式");
      return;
    }
    const recognition = new Recognition();
    recognition.lang = "zh-CN";
    recognition.continuous = true;
    recognition.interimResults = true;
    recognition.onresult = (event) => {
      let transcript = "";
      for (let index = Math.max(0, event.results.length - 3); index < event.results.length; index += 1) {
        transcript += event.results[index][0]?.transcript ?? "";
      }
      updateFromSpeech(transcript);
    };
    recognition.onerror = () => {
      setIsListening(false);
      setToast("语音识别暂停，可点按重新开始");
    };
    recognition.onend = () => setIsListening(false);
    recognitionRef.current = recognition;
    recognition.start();
    setIsListening(true);
    setDemoFollowing(false);
  }, [updateFromSpeech]);

  const toggleListening = () => {
    if (isListening) {
      setDemoFollowing(false);
      stopListening();
    } else {
      startListening();
    }
  };

  const stopRecording = () => {
    if (recorderRef.current?.state === "recording") recorderRef.current.stop();
    setIsRecording(false);
    stopListening();
    setDemoFollowing(false);
  };

  const startRecording = async () => {
    const stream = streamRef.current ?? await startCamera();
    if (!stream) return;
    for (let value = 3; value >= 1; value -= 1) {
      setCountdown(value);
      await new Promise((resolve) => window.setTimeout(resolve, 700));
    }
    setCountdown(null);
    chunksRef.current = [];
    const preferredType = [
      "video/mp4;codecs=h264,aac",
      "video/webm;codecs=vp9,opus",
      "video/webm;codecs=vp8,opus",
      "video/webm",
    ].find((type) => MediaRecorder.isTypeSupported(type));
    const recorder = preferredType
      ? new MediaRecorder(stream, { mimeType: preferredType })
      : new MediaRecorder(stream);
    recorder.ondataavailable = (event) => {
      if (event.data.size) chunksRef.current.push(event.data);
    };
    recorder.onstop = () => {
      const outputType = recorder.mimeType || preferredType || "video/mp4";
      const blob = new Blob(chunksRef.current, { type: outputType });
      const url = URL.createObjectURL(blob);
      const link = document.createElement("a");
      link.href = url;
      const extension = outputType.includes("mp4") ? "mp4" : "webm";
      link.download = `回声提词器-${new Date().toISOString().slice(0, 19)}.${extension}`;
      link.click();
      window.setTimeout(() => URL.revokeObjectURL(url), 1000);
      setToast("原始镜头视频已保存，不含提词文字");
    };
    recorderRef.current = recorder;
    recorder.start(500);
    setRecordingSeconds(0);
    setIsRecording(true);
    if (!isListening) startListening();
  };

  const toggleRecording = () => {
    if (isRecording) stopRecording();
    else void startRecording();
  };

  useEffect(() => {
    const onKeyDown = (event: KeyboardEvent) => {
      if (screen !== "prompter" || showSettings || showScriptPanel) return;
      if (event.code === "Space") {
        event.preventDefault();
        toggleRecording();
      }
      if (event.code === "ArrowDown") setCurrentIndex((value) => Math.min(segments.length - 1, value + 1));
      if (event.code === "ArrowUp") setCurrentIndex((value) => Math.max(0, value - 1));
    };
    window.addEventListener("keydown", onKeyDown);
    return () => window.removeEventListener("keydown", onKeyDown);
  });

  const saveScript = () => {
    const next = draft.trim() || DEFAULT_SCRIPT;
    setScript(next);
    setDraft(next);
    setCurrentIndex(0);
    window.localStorage.setItem("echo-script", next);
    setScreen("prompter");
    setToast("稿件已保存");
  };

  if (screen === "editor") {
    const draftCount = normalizeText(draft).length;
    return (
      <main className="editor-page">
        <header className="editor-header">
          <button className="quiet-button" onClick={() => { setDraft(script); setScreen("prompter"); }}>取消</button>
          <div>
            <span className="eyebrow">编辑稿件</span>
            <h1>让文字更适合开口表达</h1>
          </div>
          <button className="save-button" onClick={saveScript}>保存稿件</button>
        </header>
        <section className="editor-workspace">
          <div className="editor-meta">
            <div>
              <span className="status-dot" />
              <span>自动保存至此设备</span>
            </div>
            <span>{draftCount} 字 · 约 {Math.max(1, Math.ceil(draftCount / 220))} 分钟</span>
          </div>
          <textarea
            aria-label="稿件内容"
            value={draft}
            onChange={(event) => setDraft(event.target.value)}
            placeholder="在这里粘贴或输入你的稿件……"
            autoFocus
          />
          <footer className="editor-footer">
            <button onClick={() => setDraft("")}>清空</button>
            <p>小提示：短句与自然停顿，会让语音跟随更准确。</p>
            <button onClick={() => setDraft(DEFAULT_SCRIPT)}>恢复示例</button>
          </footer>
        </section>
      </main>
    );
  }

  return (
    <main className="app-shell">
      <aside className="sidebar">
        <div className="brand-lockup">
          <div className="brand-mark"><span /></div>
          <div><strong>回声</strong><small>AI 跟随提词器</small></div>
        </div>
        <nav aria-label="主导航">
          <button className={screen === "prompter" ? "active" : ""} onClick={() => setScreen("prompter")}><span>●</span>提词拍摄</button>
          <button className={screen === "library" ? "active" : ""} onClick={() => setScreen("library")}><span>≡</span>我的稿件</button>
        </nav>
        <div className="sidebar-spacer" />
        <div className="privacy-note">
          <span className="privacy-icon">◇</span>
          <div><strong>画面保持纯净</strong><p>录制文件仅包含原始镜头，提词文字不会出现在成片中。</p></div>
        </div>
        <div className="profile-row"><span>BR</span><div><strong>创作空间</strong><small>所有稿件仅存本机</small></div><b>···</b></div>
      </aside>

      <section className="stage-area">
        {screen === "library" ? (
          <section className="library-view">
            <header>
              <div><span className="eyebrow">我的稿件</span><h1>下一次表达，从这里开始</h1></div>
              <button className="primary-button" onClick={() => { setDraft(""); setScreen("editor"); }}>＋ 新建稿件</button>
            </header>
            <div className="library-grid">
              <article className="script-card featured" onClick={() => setScreen("prompter")}>
                <div className="card-top"><span>最近编辑</span><b>···</b></div>
                <h2>让表达自然发生</h2>
                <p>{segments[0]}</p>
                <footer><span>{characterCount} 字 · 约 {Math.max(1, Math.ceil(characterCount / 220))} 分钟</span><strong>继续拍摄 →</strong></footer>
              </article>
              <button className="new-card" onClick={() => { setDraft(""); setScreen("editor"); }}><span>＋</span><strong>创建一篇新稿件</strong><small>粘贴文案或从空白开始</small></button>
            </div>
          </section>
        ) : (
          <section className="camera-shell">
            <div className="camera-view">
              <video ref={videoRef} className={`camera-feed ${facingMode === "user" ? "front-camera" : ""}`} muted playsInline />
              {!cameraReady && <div className="mock-scene" aria-hidden="true"><span className="window-glow" /><span className="desk-line" /><span className="person-shape" /></div>}
              <div className="camera-vignette" />
              <header className="camera-header">
                <button className="glass-button mobile-back" onClick={() => setScreen("library")} aria-label="返回稿件库">‹</button>
                <div className={`recording-badge ${isRecording ? "live" : ""}`}><span />{isRecording ? formatTime(recordingSeconds) : "准备拍摄"}</div>
                <div className="header-actions">
                  <button className="glass-button" onClick={switchCamera} aria-label="切换摄像头">↻</button>
                  <button className="glass-button" onClick={() => setShowSettings(true)} aria-label="提词器设置">Aa</button>
                </div>
              </header>

              <div className="focus-guide"><span /><span /></div>
              <section
                className={`prompter-overlay ${mirrorText ? "mirrored" : ""}`}
                style={{ "--prompter-size": `${fontSize}px`, "--overlay-opacity": overlayOpacity / 100 } as React.CSSProperties}
              >
                <div className="reading-marker"><span /></div>
                <div className="script-scroll">
                  {segments.map((line, index) => (
                    <p
                      key={`${line.slice(0, 12)}-${index}`}
                      ref={(node) => { lineRefs.current[index] = node; }}
                      className={index === currentIndex ? "current" : index < currentIndex ? "read" : "upcoming"}
                      onClick={() => setCurrentIndex(index)}
                    >
                      {line}
                    </p>
                  ))}
                </div>
              </section>

              {!cameraReady && (
                <button className="camera-permission" onClick={() => void startCamera()}>
                  <span className="lens-icon" />
                  <div><strong>开启真实镜头</strong><small>{cameraError || "用于预览与录制，文字不会进入成片"}</small></div>
                  <b>→</b>
                </button>
              )}

              <div className="speech-status">
                <button className={`speech-pill ${isListening ? "listening" : ""}`} onClick={toggleListening}>
                  <span className="spark">✦</span>
                  <div><strong>{isListening ? "AI 正在跟随你的声音" : "点按开启 AI 语音跟随"}</strong><small>{recognizedText ? `刚刚听到：${recognizedText.slice(-16)}` : "停顿或临场发挥时会耐心等待"}</small></div>
                  <div className="waveform" aria-hidden="true"><i /><i /><i /><i /></div>
                </button>
              </div>

              <footer className="camera-controls">
                <button className="round-control" onClick={() => setShowScriptPanel(true)} aria-label="查看稿件"><span className="lines-icon">≡</span><small>稿件</small></button>
                <button className={`record-button ${isRecording ? "recording" : ""}`} onClick={toggleRecording} aria-label={isRecording ? "停止录制" : "开始录制"}><span /></button>
                <button className="round-control" onClick={() => setShowSettings(true)} aria-label="提词器设置"><span className="adjust-icon">⌁</span><small>调节</small></button>
              </footer>

              <div className="progress-track"><span style={{ width: `${Math.max(4, progress * 100)}%` }} /></div>
              {countdown !== null && <div className="countdown"><span>{countdown}</span><small>看向镜头</small></div>}
            </div>
          </section>
        )}
      </section>

      {showSettings && (
        <div className="sheet-backdrop" onClick={() => setShowSettings(false)}>
          <section className="settings-sheet" onClick={(event) => event.stopPropagation()}>
            <div className="sheet-handle" />
            <header><div><span className="eyebrow">拍摄设置</span><h2>把提词调到最顺眼</h2></div><button onClick={() => setShowSettings(false)}>完成</button></header>
            <label><span><strong>文字大小</strong><small>{fontSize}px</small></span><input type="range" min="25" max="46" value={fontSize} onChange={(event) => setFontSize(Number(event.target.value))} /></label>
            <label><span><strong>浮层深度</strong><small>{overlayOpacity}%</small></span><input type="range" min="34" max="82" value={overlayOpacity} onChange={(event) => setOverlayOpacity(Number(event.target.value))} /></label>
            <button className={`toggle-row ${mirrorText ? "on" : ""}`} onClick={() => setMirrorText((value) => !value)}><span><strong>镜像提词</strong><small>适合搭配镜前提词器使用</small></span><i><b /></i></button>
            <div className="shortcut-note"><span>⌨</span><p><strong>桌面快捷键</strong> 空格开始录制，上下方向键微调进度。</p></div>
          </section>
        </div>
      )}

      {showScriptPanel && (
        <div className="sheet-backdrop" onClick={() => setShowScriptPanel(false)}>
          <section className="script-sheet" onClick={(event) => event.stopPropagation()}>
            <div className="sheet-handle" />
            <header><div><span className="eyebrow">当前稿件</span><h2>让表达自然发生</h2></div><button onClick={() => setShowScriptPanel(false)}>继续拍摄</button></header>
            <div className="script-preview">{segments.map((line, index) => <p key={line.slice(0, 14)} className={index === currentIndex ? "active" : ""} onClick={() => { setCurrentIndex(index); setShowScriptPanel(false); }}>{line}</p>)}</div>
            <button className="edit-script-button" onClick={() => { setShowScriptPanel(false); setDraft(script); setScreen("editor"); }}>编辑这篇稿件</button>
          </section>
        </div>
      )}

      {toast && <div className="toast"><span>✓</span>{toast}</div>}
    </main>
  );
}
