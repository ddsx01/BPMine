//go:build android

package main

/*
#include <jni.h>
#include <stdlib.h>

static JavaVM* g_vm = NULL;
static jclass g_bridge_cls = NULL;

static void bridge_save_vm(JNIEnv* env, jclass cls) {
    if (g_vm == NULL) {
        (*env)->GetJavaVM(env, &g_vm);
    }
    if (g_bridge_cls == NULL && cls != NULL) {
        g_bridge_cls = (jclass)(*env)->NewGlobalRef(env, cls);
    }
}

static JNIEnv* bridge_attach(int* attached) {
    *attached = 0;
    if (g_vm == NULL) return NULL;
    JNIEnv* env = NULL;
    jint rc = (*g_vm)->GetEnv(g_vm, (void**)&env, JNI_VERSION_1_6);
    if (rc == JNI_EDETACHED) {
        if ((*g_vm)->AttachCurrentThread(g_vm, &env, NULL) != 0) return NULL;
        *attached = 1;
    }
    return env;
}

static void bridge_detach(int attached) {
    if (attached && g_vm != NULL) {
        (*g_vm)->DetachCurrentThread(g_vm);
    }
}

static void bridge_call_void(const char* name) {
    int attached = 0;
    JNIEnv* env = bridge_attach(&attached);
    if (env == NULL || g_bridge_cls == NULL) return;
    jmethodID mid = (*env)->GetStaticMethodID(env, g_bridge_cls, name, "()V");
    if (mid != NULL) (*env)->CallStaticVoidMethod(env, g_bridge_cls, mid);
    if ((*env)->ExceptionCheck(env)) (*env)->ExceptionClear(env);
    bridge_detach(attached);
}

static void bridge_call_long(const char* name, jlong v) {
    int attached = 0;
    JNIEnv* env = bridge_attach(&attached);
    if (env == NULL || g_bridge_cls == NULL) return;
    jmethodID mid = (*env)->GetStaticMethodID(env, g_bridge_cls, name, "(J)V");
    if (mid != NULL) (*env)->CallStaticVoidMethod(env, g_bridge_cls, mid, v);
    if ((*env)->ExceptionCheck(env)) (*env)->ExceptionClear(env);
    bridge_detach(attached);
}

static void bridge_call_double(const char* name, jdouble v) {
    int attached = 0;
    JNIEnv* env = bridge_attach(&attached);
    if (env == NULL || g_bridge_cls == NULL) return;
    jmethodID mid = (*env)->GetStaticMethodID(env, g_bridge_cls, name, "(D)V");
    if (mid != NULL) (*env)->CallStaticVoidMethod(env, g_bridge_cls, mid, v);
    if ((*env)->ExceptionCheck(env)) (*env)->ExceptionClear(env);
    bridge_detach(attached);
}

static void bridge_load_stream(const char* uri, jlong startMs) {
    int attached = 0;
    JNIEnv* env = bridge_attach(&attached);
    if (env == NULL || g_bridge_cls == NULL) return;
    jmethodID mid = (*env)->GetStaticMethodID(env, g_bridge_cls, "onLoadStream", "(Ljava/lang/String;J)V");
    if (mid != NULL) {
        jstring juri = (*env)->NewStringUTF(env, uri);
        (*env)->CallStaticVoidMethod(env, g_bridge_cls, mid, juri, startMs);
        (*env)->DeleteLocalRef(env, juri);
    }
    if ((*env)->ExceptionCheck(env)) (*env)->ExceptionClear(env);
    bridge_detach(attached);
}

static void bridge_metadata(const char* title, const char* artist, const char* artUrl, jboolean playing) {
    int attached = 0;
    JNIEnv* env = bridge_attach(&attached);
    if (env == NULL || g_bridge_cls == NULL) return;
    jmethodID mid = (*env)->GetStaticMethodID(env, g_bridge_cls, "onMetadata", "(Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;Z)V");
    if (mid != NULL) {
        jstring jt = (*env)->NewStringUTF(env, title);
        jstring ja = (*env)->NewStringUTF(env, artist);
        jstring ju = (*env)->NewStringUTF(env, artUrl);
        (*env)->CallStaticVoidMethod(env, g_bridge_cls, mid, jt, ja, ju, playing);
        (*env)->DeleteLocalRef(env, jt);
        (*env)->DeleteLocalRef(env, ja);
        (*env)->DeleteLocalRef(env, ju);
    }
    if ((*env)->ExceptionCheck(env)) (*env)->ExceptionClear(env);
    bridge_detach(attached);
}
static char* bridge_eval_js(const char* data, int len, int* outLen) {
    *outLen = 0;
    int attached = 0;
    JNIEnv* env = bridge_attach(&attached);
    if (env == NULL || g_bridge_cls == NULL) return NULL;
    jmethodID mid = (*env)->GetStaticMethodID(env, g_bridge_cls, "onEvalJS", "([B)[B");
    if (mid == NULL) {
        if ((*env)->ExceptionCheck(env)) (*env)->ExceptionClear(env);
        bridge_detach(attached);
        return NULL;
    }
    jbyteArray jcode = (*env)->NewByteArray(env, len);
    if (jcode == NULL) {
        bridge_detach(attached);
        return NULL;
    }
    if (len > 0) {
        (*env)->SetByteArrayRegion(env, jcode, 0, len, (const jbyte*)data);
    }
    jbyteArray jres = (jbyteArray)(*env)->CallStaticObjectMethod(env, g_bridge_cls, mid, jcode);
    (*env)->DeleteLocalRef(env, jcode);
    if ((*env)->ExceptionCheck(env)) {
        (*env)->ExceptionClear(env);
        bridge_detach(attached);
        return NULL;
    }
    char* buf = NULL;
    if (jres != NULL) {
        jsize rlen = (*env)->GetArrayLength(env, jres);
        buf = (char*)malloc((size_t)rlen + 1);
        if (buf != NULL) {
            if (rlen > 0) {
                (*env)->GetByteArrayRegion(env, jres, 0, rlen, (jbyte*)buf);
            }
            buf[rlen] = '\0';
            *outLen = (int)rlen;
        }
        (*env)->DeleteLocalRef(env, jres);
    }
    bridge_detach(attached);
    return buf;
}

static const char* bridge_get_utf(JNIEnv* env, jstring s) {
    if (env == NULL || s == NULL) return NULL;
    return (*env)->GetStringUTFChars(env, s, NULL);
}

static void bridge_release_utf(JNIEnv* env, jstring s, const char* c) {
    if (env == NULL || s == NULL || c == NULL) return;
    (*env)->ReleaseStringUTFChars(env, s, c);
}
*/
import "C"

import (
	"context"
	"encoding/json"
	"errors"
	"log/slog"
	"strings"
	"sync"
	"unsafe"

	bpmineapp "bpmine/internal/app"
	"bpmine/internal/audio"
	"bpmine/internal/authflow"
	"bpmine/internal/local"
	"bpmine/internal/platform"
	"bpmine/internal/player"
	"bpmine/internal/providers/stream"
)

var (
	coreMu     sync.Mutex
	coreInst   *bpmineapp.App
	bridgeInst *audio.BridgeEngine
)

func initCore(filesDir, cacheDir string) *bpmineapp.App {
	coreMu.Lock()
	defer coreMu.Unlock()
	if coreInst != nil {
		return coreInst
	}

	bridgeInst = audio.NewBridgeEngine(audio.BridgeCallbacks{
		Load: func(uri string, startMs int64) {
			cu := C.CString(uri)
			defer C.free(unsafe.Pointer(cu))
			C.bridge_load_stream(cu, C.jlong(startMs))
		},
		Play: func() {
			cn := C.CString("onPlay")
			defer C.free(unsafe.Pointer(cn))
			C.bridge_call_void(cn)
		},
		Pause: func() {
			cn := C.CString("onPause")
			defer C.free(unsafe.Pointer(cn))
			C.bridge_call_void(cn)
		},
		Stop: func() {
			cn := C.CString("onStop")
			defer C.free(unsafe.Pointer(cn))
			C.bridge_call_void(cn)
		},
		Seek: func(posMs int64) {
			cn := C.CString("onSeek")
			defer C.free(unsafe.Pointer(cn))
			C.bridge_call_long(cn, C.jlong(posMs))
		},
		SetVolume: func(v float64) {
			cn := C.CString("onSetVolume")
			defer C.free(unsafe.Pointer(cn))
			C.bridge_call_double(cn, C.jdouble(v))
		},
	})

	platform.SetCallback(func(snap player.Snapshot) {
		title, artist, art := "", "", ""
		if snap.Current != nil {
			title = snap.Current.Title
			artist = snap.Current.Artists
			art = snap.Current.ThumbnailURL
		}
		playing := C.jboolean(0)
		if snap.Status == audio.StatusPlaying {
			playing = C.jboolean(1)
		}
		ct := C.CString(title)
		ca := C.CString(artist)
		cu := C.CString(art)
		defer C.free(unsafe.Pointer(ct))
		defer C.free(unsafe.Pointer(ca))
		defer C.free(unsafe.Pointer(cu))
		C.bridge_metadata(ct, ca, cu, playing)
	})

	authflow.RegisterAndroidLauncher(func() {
		cn := C.CString("onLaunchSignIn")
		defer C.free(unsafe.Pointer(cn))
		C.bridge_call_void(cn)
	})

	stream.SetJSEvaluator(func(name, code string) (string, error) {
		var outLen C.int
		var ptr *C.char
		if len(code) > 0 {
			b := []byte(code)
			ptr = (*C.char)(unsafe.Pointer(&b[0]))
		}
		resPtr := C.bridge_eval_js(ptr, C.int(len(code)), &outLen)
		if resPtr == nil {
			return "", errors.New("android WebView JS eval returned null for " + name)
		}
		defer C.free(unsafe.Pointer(resPtr))
		res := C.GoStringN(resPtr, outLen)
		if strings.HasPrefix(res, "ERR:") {
			return "", errors.New(strings.TrimPrefix(res, "ERR:"))
		}
		return strings.TrimPrefix(res, "OK:"), nil
	})

	core, err := bpmineapp.New(context.Background(), bpmineapp.Options{
		ConfigDir: filesDir,
		CacheDir:  cacheDir,
		Engine:    bridgeInst,
	})
	if err != nil {
		slog.Error("failed to initialize BPMine android core", "err", err)
		return nil
	}
	coreInst = core
	return coreInst
}

func getCore() *bpmineapp.App {
	coreMu.Lock()
	c := coreInst
	coreMu.Unlock()
	if c != nil {
		return c
	}
	return initCore("", "")
}

func jstringToGo(env *C.JNIEnv, js C.jstring) string {
	if env == nil || js == 0 {
		return ""
	}
	cs := C.bridge_get_utf(env, js)
	if cs == nil {
		return ""
	}
	defer C.bridge_release_utf(env, js, cs)
	return C.GoString(cs)
}

//export Java_app_bpmine_android_GoBridge_nativeInit
func Java_app_bpmine_android_GoBridge_nativeInit(env *C.JNIEnv, cls C.jclass, filesDir C.jstring, cacheDir C.jstring) {
	C.bridge_save_vm(env, cls)
	fd := jstringToGo(env, filesDir)
	cd := jstringToGo(env, cacheDir)
	if fd == "" {
		fd = "/data/user/0/app.bpmine.android/files"
	}
	if cd == "" {
		cd = "/data/user/0/app.bpmine.android/cache"
	}
	initCore(fd, cd)
}

//export Java_app_bpmine_android_GoBridge_nativeOnPlaybackState
func Java_app_bpmine_android_GoBridge_nativeOnPlaybackState(env *C.JNIEnv, cls C.jclass, status C.jint, posMs C.jlong, durMs C.jlong, buffering C.jboolean) {
	if bridgeInst != nil {
		bridgeInst.OnStateChanged(audio.Status(status), int64(posMs), int64(durMs), buffering != 0)
	}
}

//export Java_app_bpmine_android_GoBridge_nativeOnTrackEnded
func Java_app_bpmine_android_GoBridge_nativeOnTrackEnded(env *C.JNIEnv, cls C.jclass) {
	if bridgeInst != nil {
		bridgeInst.OnTrackEnded()
	}
}

//export Java_app_bpmine_android_GoBridge_nativeOnPlaybackError
func Java_app_bpmine_android_GoBridge_nativeOnPlaybackError(env *C.JNIEnv, cls C.jclass, msg C.jstring) {
	if bridgeInst != nil {
		s := jstringToGo(env, msg)
		if s == "" {
			s = "exoplayer playback error"
		}
		bridgeInst.OnError(errors.New(s))
	}
}

//export Java_app_bpmine_android_GoBridge_nativeOnMediaAction
func Java_app_bpmine_android_GoBridge_nativeOnMediaAction(env *C.JNIEnv, cls C.jclass, action C.jint) {
	c := getCore()
	if c == nil {
		return
	}
	switch int(action) {
	case 0:
		_ = c.Player.TogglePlayPause()
	case 1:
		go func() { _ = c.Player.Next(context.Background()) }()
	case 2:
		go func() { _ = c.Player.Prev(context.Background()) }()
	}
}

//export Java_app_bpmine_android_GoBridge_nativeSubmitLocalSongs
func Java_app_bpmine_android_GoBridge_nativeSubmitLocalSongs(env *C.JNIEnv, cls C.jclass, jsonBatch C.jstring) {
	raw := jstringToGo(env, jsonBatch)
	if raw == "" {
		return
	}
	c := getCore()
	if c == nil {
		return
	}
	var tracks []local.Track
	if err := json.Unmarshal([]byte(raw), &tracks); err == nil {
		_ = local.UpsertAndroidTracks(context.Background(), c.DB, tracks)
	}
}

//export Java_app_bpmine_android_GoBridge_nativeOnSignInResult
func Java_app_bpmine_android_GoBridge_nativeOnSignInResult(env *C.JNIEnv, cls C.jclass, cookies C.jstring) {
	c := jstringToGo(env, cookies)
	if c == "" {
		authflow.CompleteAndroidSignIn("", errors.New("sign-in canceled"))
		return
	}
	authflow.CompleteAndroidSignIn(c, nil)
}
