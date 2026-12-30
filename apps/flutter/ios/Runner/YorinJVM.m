#import "YorinJVM.h"
#ifdef YORIN_JVM
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>
#include <jni.h>
#include <pthread.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#define YORIN_JVM_EXPORT __attribute__((used, visibility("default")))

static JavaVM *vm;
static jclass hostClass;
static jmethodID callMethod;
static double createMs = -1, hostMs = -1;
static pthread_mutex_t startLock = PTHREAD_MUTEX_INITIALIZER;

static double now(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return t.tv_sec * 1e3 + t.tv_nsec / 1e6;
}

// The external (WebAssembly) converter the app registers before the VM starts (Yorin Dev, YorinJVM.h).
static yorin_convert_fn externalConverter;

YORIN_JVM_EXPORT void yorin_jvm_set_converter(yorin_convert_fn fn) { externalConverter = fn; }

static char *copy(const char *s) { return strdup(s ? s : ""); }

static char *describe(JNIEnv *env) {
    jthrowable error = (*env)->ExceptionOccurred(env);
    if (!error) return copy("unknown error");
    (*env)->ExceptionClear(env);
    jclass object = (*env)->FindClass(env, "java/lang/Object");
    jmethodID toString = (*env)->GetMethodID(env, object, "toString", "()Ljava/lang/String;");
    jstring text = (*env)->CallObjectMethod(env, error, toString);
    if ((*env)->ExceptionCheck(env) || !text) { (*env)->ExceptionClear(env); return copy("error"); }
    const char *utf = (*env)->GetStringUTFChars(env, text, NULL);
    char *out = copy(utf);
    (*env)->ReleaseStringUTFChars(env, text, utf);
    return out;
}

// NativeHostHttp.execute0: one request with URLSession, no redirects followed, no cookies kept.

@interface YorinNoRedirects : NSObject <NSURLSessionTaskDelegate>
@end
@implementation YorinNoRedirects
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task
    willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request
    completionHandler:(void (^)(NSURLRequest *))completionHandler {
    completionHandler(nil);
}
@end

static NSURLSession *session(void) {
    static NSURLSession *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSURLSessionConfiguration *c = [NSURLSessionConfiguration ephemeralSessionConfiguration];
        c.HTTPCookieStorage = nil;
        c.HTTPShouldSetCookies = NO;
        c.HTTPCookieAcceptPolicy = NSHTTPCookieAcceptPolicyNever;
        c.URLCache = nil;
        c.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
        c.HTTPMaximumConnectionsPerHost = 6;
        shared = [NSURLSession sessionWithConfiguration:c delegate:[YorinNoRedirects new] delegateQueue:nil];
    });
    return shared;
}

static NSString *nsString(JNIEnv *env, jstring s) {
    if (!s) return nil;
    const jchar *chars = (*env)->GetStringChars(env, s, NULL);
    NSString *out = [NSString stringWithCharacters:chars length:(*env)->GetStringLength(env, s)];
    (*env)->ReleaseStringChars(env, s, chars);
    return out;
}

static jstring jString(JNIEnv *env, NSString *s) {
    NSUInteger n = s.length;
    unichar *buffer = malloc(sizeof(unichar) * (n ? n : 1));
    [s getCharacters:buffer range:NSMakeRange(0, n)];
    jstring out = (*env)->NewString(env, buffer, (jsize)n);
    free(buffer);
    return out;
}

/// One Set-Cookie line per cookie: URLSession joins repeated headers with ", ", which dates in Expires also contain.
static NSString *setCookieLine(NSHTTPCookie *c) {
    NSMutableString *line = [NSMutableString stringWithFormat:@"%@=%@", c.name, c.value];
    if (c.domain.length && [c.properties objectForKey:NSHTTPCookieDomain] && [c.domain hasPrefix:@"."])
        [line appendFormat:@"; Domain=%@", [c.domain substringFromIndex:1]];
    if (c.path.length) [line appendFormat:@"; Path=%@", c.path];
    if (c.expiresDate) [line appendFormat:@"; Max-Age=%ld", (long)MAX(0, [c.expiresDate timeIntervalSinceNow])];
    if (c.isSecure) [line appendString:@"; Secure"];
    if (c.isHTTPOnly) [line appendString:@"; HttpOnly"];
    return line;
}

static jobjectArray JNICALL execute0(JNIEnv *env, jclass cls, jstring jmethod, jstring jurl, jobjectArray jheaders,
                                     jbyteArray jbody, jlong timeoutMillis) {
    NSURL *url = [NSURL URLWithString:nsString(env, jurl)];
    if (!url) {
        (*env)->ThrowNew(env, (*env)->FindClass(env, "java/io/IOException"), "bad URL");
        return NULL;
    }
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    request.HTTPMethod = nsString(env, jmethod);
    request.timeoutInterval = MAX(1, timeoutMillis / 1000.0);
    request.HTTPShouldHandleCookies = NO;
    jsize count = (*env)->GetArrayLength(env, jheaders);
    for (jsize i = 0; i + 1 < count; i += 2) {
        jstring name = (*env)->GetObjectArrayElement(env, jheaders, i);
        jstring value = (*env)->GetObjectArrayElement(env, jheaders, i + 1);
        [request addValue:nsString(env, value) forHTTPHeaderField:nsString(env, name)];
        (*env)->DeleteLocalRef(env, name);
        (*env)->DeleteLocalRef(env, value);
    }
    if (jbody) {
        jsize n = (*env)->GetArrayLength(env, jbody);
        NSMutableData *body = [NSMutableData dataWithLength:n];
        (*env)->GetByteArrayRegion(env, jbody, 0, n, body.mutableBytes);
        request.HTTPBody = body;
    }

    __block NSData *data;
    __block NSHTTPURLResponse *response;
    __block NSError *error;
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    NSURLSessionDataTask *task = [session() dataTaskWithRequest:request
        completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
            data = d;
            response = (NSHTTPURLResponse *)r;
            error = e;
            dispatch_semaphore_signal(done);
        }];
    [task resume];
    dispatch_semaphore_wait(done, DISPATCH_TIME_FOREVER);
    if (!response || ![response isKindOfClass:[NSHTTPURLResponse class]]) {
        NSString *message = error.localizedDescription ?: @"no answer";
        (*env)->ThrowNew(env, (*env)->FindClass(env, "java/io/IOException"), message.UTF8String);
        return NULL;
    }

    NSMutableArray<NSString *> *pairs = [NSMutableArray array];
    [response.allHeaderFields enumerateKeysAndObjectsUsingBlock:^(NSString *name, NSString *value, BOOL *stop) {
        NSString *lower = name.lowercaseString;
        // URLSession already undid the encoding; the length is the compressed one.
        if ([lower isEqualToString:@"content-encoding"] || [lower isEqualToString:@"content-length"]) return;
        if ([lower isEqualToString:@"set-cookie"]) {
            for (NSHTTPCookie *c in [NSHTTPCookie cookiesWithResponseHeaderFields:@{@"Set-Cookie": value} forURL:url]) {
                [pairs addObject:@"Set-Cookie"];
                [pairs addObject:setCookieLine(c)];
            }
            return;
        }
        [pairs addObject:name];
        [pairs addObject:value];
    }];

    jclass objectClass = (*env)->FindClass(env, "java/lang/Object");
    jclass stringClass = (*env)->FindClass(env, "java/lang/String");
    jclass integerClass = (*env)->FindClass(env, "java/lang/Integer");
    jmethodID valueOf = (*env)->GetStaticMethodID(env, integerClass, "valueOf", "(I)Ljava/lang/Integer;");
    jobjectArray answer = (*env)->NewObjectArray(env, 4, objectClass, NULL);
    (*env)->SetObjectArrayElement(env, answer, 0,
        (*env)->CallStaticObjectMethod(env, integerClass, valueOf, (jint)response.statusCode));
    NSString *reason = [NSHTTPURLResponse localizedStringForStatusCode:response.statusCode];
    (*env)->SetObjectArrayElement(env, answer, 1, jString(env, reason.capitalizedString ?: @""));
    jobjectArray headers = (*env)->NewObjectArray(env, (jsize)pairs.count, stringClass, NULL);
    for (NSUInteger i = 0; i < pairs.count; i++) {
        jstring s = jString(env, pairs[i]);
        (*env)->SetObjectArrayElement(env, headers, (jsize)i, s);
        (*env)->DeleteLocalRef(env, s);
    }
    (*env)->SetObjectArrayElement(env, answer, 2, headers);
    jbyteArray body = (*env)->NewByteArray(env, (jsize)data.length);
    if (data.length) (*env)->SetByteArrayRegion(env, body, 0, (jsize)data.length, data.bytes);
    (*env)->SetObjectArrayElement(env, answer, 3, body);
    return answer;
}

// ExternalConverter.convert(byte[]): the cs3's bytes in, the jar's out (NULL when the app's converter could not). Runs on
// the calling Java thread, which blocks until the app's converter (a web view) is done; never the main thread.
static jbyteArray JNICALL convertExternal0(JNIEnv *env, jclass cls, jbyteArray input) {
    yorin_convert_fn fn = externalConverter;
    if (!fn || !input) return NULL;
    jsize n = (*env)->GetArrayLength(env, input);
    uint8_t *in = malloc(n ? n : 1);
    if (!in) return NULL;
    (*env)->GetByteArrayRegion(env, input, 0, n, (jbyte *)in);
    uint8_t *out = NULL;
    size_t outLength = 0;
    int status = fn(in, (size_t)n, &out, &outLength);
    free(in);
    if (status != 0 || !out) { free(out); return NULL; }
    jbyteArray result = (*env)->NewByteArray(env, (jsize)outLength);
    if (result) (*env)->SetByteArrayRegion(env, result, 0, (jsize)outLength, (const jbyte *)out);
    free(out);
    return result;
}

// NativeWebViewHost: extensions' WebViews (android.webkit.WebView stand-in) as WKWebViews. WKWebView is main-thread
// only, so every native returns at once after dispatch_async to the main queue (never dispatch_sync: the main thread
// may be waiting on an extension call). The page's events go to Java from one thread of our own, attached to the VM
// once (NativeWebViewHost.onEvent).

@interface YorinWebEvent : NSObject
@property (nonatomic) int pageId;
@property (nonatomic, copy) NSString *type, *a, *b;
@property (nonatomic, copy) NSArray *args; // NSString or NSNull
@end
@implementation YorinWebEvent
@end

static jclass webHostClass;
static jmethodID webHostEvent;
static NSMutableArray<YorinWebEvent *> *webEvents;
static pthread_mutex_t webEventLock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t webEventReady = PTHREAD_COND_INITIALIZER;

static jstring jStringOrNull(JNIEnv *env, id s) {
    return [s isKindOfClass:[NSString class]] ? jString(env, s) : NULL;
}

static void *runWebEvents(void *unused) {
    JNIEnv *env;
    JavaVMAttachArgs attach = {JNI_VERSION_21, "webview-events", NULL};
    if ((*vm)->AttachCurrentThreadAsDaemon(vm, (void **)&env, &attach) != JNI_OK) return NULL;
    jclass stringClass = (*env)->NewGlobalRef(env, (*env)->FindClass(env, "java/lang/String"));
    for (;;) {
        pthread_mutex_lock(&webEventLock);
        while (webEvents.count == 0) pthread_cond_wait(&webEventReady, &webEventLock);
        YorinWebEvent *event = webEvents.firstObject;
        [webEvents removeObjectAtIndex:0];
        pthread_mutex_unlock(&webEventLock);
        @autoreleasepool {
            if ((*env)->PushLocalFrame(env, (jint)event.args.count + 8) != 0) { (*env)->ExceptionClear(env); continue; }
            jobjectArray args = NULL;
            if (event.args) {
                args = (*env)->NewObjectArray(env, (jsize)event.args.count, stringClass, NULL);
                for (NSUInteger i = 0; args && i < event.args.count; i++)
                    (*env)->SetObjectArrayElement(env, args, (jsize)i, jStringOrNull(env, event.args[i]));
            }
            (*env)->CallStaticVoidMethod(env, webHostClass, webHostEvent, (jint)event.pageId,
                jString(env, event.type), jStringOrNull(env, event.a), jStringOrNull(env, event.b), args);
            if ((*env)->ExceptionCheck(env)) { (*env)->ExceptionDescribe(env); (*env)->ExceptionClear(env); }
            (*env)->PopLocalFrame(env, NULL);
        }
    }
    return NULL;
}

static void postWebEvent(int pageId, NSString *type, NSString *a, NSString *b, NSArray *args) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        webEvents = [NSMutableArray array];
        pthread_attr_t attr;
        pthread_attr_init(&attr);
        // The interpreter (Zero) runs Java frames on the native stack; the handler only hands work on.
        pthread_attr_setstacksize(&attr, 4 << 20);
        pthread_attr_setdetachstate(&attr, PTHREAD_CREATE_DETACHED);
        pthread_t thread;
        pthread_create(&thread, &attr, runWebEvents, NULL);
        pthread_attr_destroy(&attr);
    });
    YorinWebEvent *event = [YorinWebEvent new];
    event.pageId = pageId;
    event.type = type;
    event.a = a;
    event.b = b;
    event.args = args;
    pthread_mutex_lock(&webEventLock);
    [webEvents addObject:event];
    pthread_cond_signal(&webEventReady);
    pthread_mutex_unlock(&webEventLock);
}

/// WKUserContentController keeps its handler strongly; this one holds the page weakly, so no cycle keeps a page.
@interface YorinWeakMessages : NSObject <WKScriptMessageHandler>
@property (nonatomic, weak) id<WKScriptMessageHandler> target;
@end
@implementation YorinWeakMessages
- (void)userContentController:(WKUserContentController *)controller didReceiveScriptMessage:(WKScriptMessage *)message {
    [self.target userContentController:controller didReceiveScriptMessage:message];
}
@end

@interface YorinWebPage : NSObject <WKNavigationDelegate, WKScriptMessageHandler>
@property (nonatomic) int pageId;
@property (nonatomic, strong) WKWebView *view;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSString *> *interfaces; // name -> its script
@end

static NSMutableDictionary<NSNumber *, YorinWebPage *> *webPages; // main thread only

/// The page's cookies, one (cookie URL, Set-Cookie line) pair each, then `then` on the main thread.
static void readPageCookies(YorinWebPage *page, void (^then)(NSArray<NSString *> *pairs)) {
    [page.view.configuration.websiteDataStore.httpCookieStore getAllCookies:^(NSArray<NSHTTPCookie *> *cookies) {
        NSMutableArray<NSString *> *pairs = [NSMutableArray array];
        for (NSHTTPCookie *c in cookies) {
            NSString *host = [c.domain hasPrefix:@"."] ? [c.domain substringFromIndex:1] : c.domain;
            if (!host.length) continue;
            [pairs addObject:[NSString stringWithFormat:@"https://%@%@", host, c.path.length ? c.path : @"/"]];
            [pairs addObject:setCookieLine(c)];
        }
        then(pairs);
    }];
}

@implementation YorinWebPage
- (void)webView:(WKWebView *)webView didStartProvisionalNavigation:(WKNavigation *)navigation {
    postWebEvent(self.pageId, @"started", webView.URL.absoluteString, nil, nil);
}

- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation {
    // The cookies first, so an extension that reads CookieManager in onPageFinished sees what the page set.
    int pageId = self.pageId;
    NSString *url = webView.URL.absoluteString;
    readPageCookies(self, ^(NSArray<NSString *> *pairs) {
        postWebEvent(pageId, @"cookies", url, nil, pairs);
        postWebEvent(pageId, @"finished", url, nil, nil);
    });
}

- (void)failed:(WKWebView *)webView error:(NSError *)error {
    // A load replaced by the next one (or stopped) is not an error to the extension, as on Android.
    if ([error.domain isEqualToString:NSURLErrorDomain] && error.code == NSURLErrorCancelled) return;
    if ([error.domain isEqualToString:@"WebKitErrorDomain"] && error.code == 102) return; // frame load interrupted
    NSString *url = error.userInfo[NSURLErrorFailingURLStringErrorKey] ?: webView.URL.absoluteString;
    NSString *code = [NSString stringWithFormat:@"%ld", (long)([error.domain isEqualToString:NSURLErrorDomain] ? error.code : 0)];
    postWebEvent(self.pageId, @"error", url, error.localizedDescription, @[code]);
}

- (void)webView:(WKWebView *)webView didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    [self failed:webView error:error];
}

- (void)webView:(WKWebView *)webView didFailNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    [self failed:webView error:error];
}

- (void)webViewWebContentProcessDidTerminate:(WKWebView *)webView {
    postWebEvent(self.pageId, @"gone", nil, nil, nil);
}

- (void)userContentController:(WKUserContentController *)controller didReceiveScriptMessage:(WKScriptMessage *)message {
    NSDictionary *body = [message.body isKindOfClass:[NSDictionary class]] ? message.body : nil;
    NSString *name = body[@"name"], *method = body[@"method"];
    if (![name isKindOfClass:[NSString class]] || ![method isKindOfClass:[NSString class]]) return;
    NSMutableArray *args = [NSMutableArray array];
    for (id a in [body[@"args"] isKindOfClass:[NSArray class]] ? body[@"args"] : @[])
        [args addObject:[a isKindOfClass:[NSString class]] ? a : [NSNull null]];
    postWebEvent(self.pageId, @"js", name, method, args);
}
@end

static NSArray<NSString *> *nsStrings(JNIEnv *env, jobjectArray array) {
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    jsize n = array ? (*env)->GetArrayLength(env, array) : 0;
    for (jsize i = 0; i < n; i++) {
        jstring s = (*env)->GetObjectArrayElement(env, array, i);
        [out addObject:nsString(env, s) ?: @""];
        if (s) (*env)->DeleteLocalRef(env, s);
    }
    return out;
}

static UIWindow *webHostWindow(void) {
    UIWindow *fallback = nil;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows) {
            if (window.isKeyWindow) return window;
            if (!fallback && scene.activationState == UISceneActivationStateForegroundActive) fallback = window;
        }
    }
    return fallback;
}

static void rebuildUserScripts(YorinWebPage *page) {
    WKUserContentController *controller = page.view.configuration.userContentController;
    [controller removeAllUserScripts];
    for (NSString *script in page.interfaces.allValues)
        [controller addUserScript:[[WKUserScript alloc] initWithSource:script
                                                         injectionTime:WKUserScriptInjectionTimeAtDocumentStart
                                                      forMainFrameOnly:NO]];
}

/// Puts the jar's cookies into the page's (non-persistent) cookie store, then runs `then` on the main thread.
static void setPageCookies(YorinWebPage *page, NSArray<NSString *> *lines, NSURL *url, dispatch_block_t then) {
    WKHTTPCookieStore *store = page.view.configuration.websiteDataStore.httpCookieStore;
    dispatch_group_t group = dispatch_group_create();
    for (NSString *line in url ? lines : @[]) {
        for (NSHTTPCookie *c in [NSHTTPCookie cookiesWithResponseHeaderFields:@{@"Set-Cookie": line} forURL:url]) {
            dispatch_group_enter(group);
            [store setCookie:c completionHandler:^{ dispatch_group_leave(group); }];
        }
    }
    dispatch_group_notify(group, dispatch_get_main_queue(), then);
}

static jboolean JNICALL webLinked0(JNIEnv *env, jclass cls) { return JNI_TRUE; }

static void JNICALL webCreate0(JNIEnv *env, jclass cls, jint pageId, jstring jagent, jboolean javaScript, jboolean domStorage) {
    NSString *agent = nsString(env, jagent);
    BOOL js = javaScript == JNI_TRUE;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!webPages) webPages = [NSMutableDictionary dictionary];
        YorinWebPage *page = [YorinWebPage new];
        page.pageId = pageId;
        page.interfaces = [NSMutableDictionary dictionary];
        WKWebViewConfiguration *config = [WKWebViewConfiguration new];
        // Its own cookies and storage, in memory: the extension's cookie jar fills it before each load.
        config.websiteDataStore = [WKWebsiteDataStore nonPersistentDataStore];
        config.defaultWebpagePreferences.allowsContentJavaScript = js;
        config.allowsInlineMediaPlayback = YES;
        config.mediaTypesRequiringUserActionForPlayback = WKAudiovisualMediaTypeAll;
        YorinWeakMessages *messages = [YorinWeakMessages new];
        messages.target = page;
        [config.userContentController addScriptMessageHandler:messages name:@"yorin"];
        // An unattached WKWebView throttles its timers and may never finish a page's scripts: it sits in the app's
        // window, behind everything and nearly transparent, never touchable. It has the window's size, since pages
        // read it (a 1x1 view looks like no browser).
        UIWindow *window = webHostWindow();
        CGRect frame = window ? window.bounds : CGRectMake(0, 0, 390, 844);
        WKWebView *view = [[WKWebView alloc] initWithFrame:frame configuration:config];
        // The extension's user agent (by default the host's, which OkHttp also sends: cookies a page earns are tied
        // to it, so the two should match).
        if (agent.length) view.customUserAgent = agent;
        view.navigationDelegate = page;
        view.userInteractionEnabled = NO;
        view.alpha = 0.01;
        view.accessibilityElementsHidden = YES;
        if (window) [window insertSubview:view atIndex:0];
        page.view = view;
        webPages[@(pageId)] = page;
    });
}

static void JNICALL webLoad0(JNIEnv *env, jclass cls, jint pageId, jstring jurl, jobjectArray jheaders, jobjectArray jcookies) {
    NSURL *url = [NSURL URLWithString:nsString(env, jurl) ?: @""];
    NSArray<NSString *> *headers = nsStrings(env, jheaders), *cookies = nsStrings(env, jcookies);
    NSString *given = nsString(env, jurl);
    dispatch_async(dispatch_get_main_queue(), ^{
        YorinWebPage *page = webPages[@(pageId)];
        if (!page) return;
        if (!url) {
            postWebEvent(pageId, @"error", given, @"bad URL", @[@"-1000"]);
            return;
        }
        NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
        for (NSUInteger i = 0; i + 1 < headers.count; i += 2) [request setValue:headers[i + 1] forHTTPHeaderField:headers[i]];
        setPageCookies(page, cookies, url, ^{
            if (webPages[@(pageId)] == page) [page.view loadRequest:request];
        });
    });
}

static void JNICALL webLoadData0(JNIEnv *env, jclass cls, jint pageId, jstring jbase, jstring jdata, jstring jmime,
                                 jobjectArray jcookies) {
    NSString *baseText = nsString(env, jbase);
    NSURL *base = baseText ? [NSURL URLWithString:baseText] : nil;
    NSString *data = nsString(env, jdata) ?: @"";
    NSString *mime = nsString(env, jmime) ?: @"text/html";
    NSArray<NSString *> *cookies = nsStrings(env, jcookies);
    dispatch_async(dispatch_get_main_queue(), ^{
        YorinWebPage *page = webPages[@(pageId)];
        if (!page) return;
        setPageCookies(page, cookies, base, ^{
            if (webPages[@(pageId)] != page) return;
            if ([mime.lowercaseString hasPrefix:@"text/html"]) {
                [page.view loadHTMLString:data baseURL:base];
            } else {
                [page.view loadData:[data dataUsingEncoding:NSUTF8StringEncoding] MIMEType:mime
                    characterEncodingName:@"UTF-8" baseURL:base ?: [NSURL URLWithString:@"about:blank"]];
            }
        });
    });
}

static void JNICALL webEval0(JNIEnv *env, jclass cls, jint pageId, jint call, jstring jscript) {
    NSString *script = nsString(env, jscript) ?: @"";
    NSString *callId = [NSString stringWithFormat:@"%d", (int)call];
    dispatch_async(dispatch_get_main_queue(), ^{
        YorinWebPage *page = webPages[@(pageId)];
        if (!page) { postWebEvent(pageId, @"eval", callId, @"null", nil); return; }
        // The script (NativeWebViewHost.evalScript) answers its value as JSON text.
        [page.view evaluateJavaScript:script completionHandler:^(id result, NSError *error) {
            postWebEvent(pageId, @"eval", callId, [result isKindOfClass:[NSString class]] ? result : @"null", nil);
        }];
    });
}

static void JNICALL webAddInterface0(JNIEnv *env, jclass cls, jint pageId, jstring jname, jstring jscript) {
    NSString *name = nsString(env, jname) ?: @"", *script = nsString(env, jscript) ?: @"";
    dispatch_async(dispatch_get_main_queue(), ^{
        YorinWebPage *page = webPages[@(pageId)];
        if (!page) return;
        page.interfaces[name] = script;
        rebuildUserScripts(page);
        [page.view evaluateJavaScript:script completionHandler:nil];
    });
}

static void JNICALL webRemoveInterface0(JNIEnv *env, jclass cls, jint pageId, jstring jname) {
    NSString *name = nsString(env, jname) ?: @"";
    dispatch_async(dispatch_get_main_queue(), ^{
        YorinWebPage *page = webPages[@(pageId)];
        if (!page) return;
        [page.interfaces removeObjectForKey:name];
        rebuildUserScripts(page);
    });
}

static void JNICALL webCookies0(JNIEnv *env, jclass cls, jint pageId, jstring jurl) {
    NSString *url = nsString(env, jurl);
    dispatch_async(dispatch_get_main_queue(), ^{
        YorinWebPage *page = webPages[@(pageId)];
        if (!page) return;
        readPageCookies(page, ^(NSArray<NSString *> *pairs) { postWebEvent(pageId, @"cookies", url, nil, pairs); });
    });
}

static void JNICALL webStop0(JNIEnv *env, jclass cls, jint pageId) {
    dispatch_async(dispatch_get_main_queue(), ^{ [webPages[@(pageId)].view stopLoading]; });
}

static void JNICALL webDestroy0(JNIEnv *env, jclass cls, jint pageId) {
    dispatch_async(dispatch_get_main_queue(), ^{
        YorinWebPage *page = webPages[@(pageId)];
        if (!page) { postWebEvent(pageId, @"closed", nil, nil, nil); return; }
        [webPages removeObjectForKey:@(pageId)];
        [page.view stopLoading];
        readPageCookies(page, ^(NSArray<NSString *> *pairs) {
            postWebEvent(pageId, @"cookies", page.view.URL.absoluteString, nil, pairs);
            WKUserContentController *controller = page.view.configuration.userContentController;
            [controller removeScriptMessageHandlerForName:@"yorin"];
            [controller removeAllUserScripts];
            page.view.navigationDelegate = nil;
            [page.view removeFromSuperview];
            page.view = nil;
            postWebEvent(pageId, @"closed", nil, nil, nil);
        });
    });
}

/// Registers NativeWebViewHost's natives before IosHost.start, which then offers extensions WebViews. A runtime
/// without the class (an older download) keeps WebViews unavailable.
static void registerWebViewHost(JNIEnv *env) {
    jclass cls = (*env)->FindClass(env, "app/yorin/extensionhost/ios/NativeWebViewHost");
    if (!cls) { (*env)->ExceptionClear(env); return; }
    JNINativeMethod natives[] = {
        {"linked0", "()Z", (void *)webLinked0},
        {"create0", "(ILjava/lang/String;ZZ)V", (void *)webCreate0},
        {"load0", "(ILjava/lang/String;[Ljava/lang/String;[Ljava/lang/String;)V", (void *)webLoad0},
        {"loadData0", "(ILjava/lang/String;Ljava/lang/String;Ljava/lang/String;[Ljava/lang/String;)V", (void *)webLoadData0},
        {"eval0", "(IILjava/lang/String;)V", (void *)webEval0},
        {"addInterface0", "(ILjava/lang/String;Ljava/lang/String;)V", (void *)webAddInterface0},
        {"removeInterface0", "(ILjava/lang/String;)V", (void *)webRemoveInterface0},
        {"cookies0", "(ILjava/lang/String;)V", (void *)webCookies0},
        {"stop0", "(I)V", (void *)webStop0},
        {"destroy0", "(I)V", (void *)webDestroy0},
    };
    jmethodID event = (*env)->GetStaticMethodID(env, cls, "onEvent",
        "(ILjava/lang/String;Ljava/lang/String;Ljava/lang/String;[Ljava/lang/String;)V");
    if (!event || (*env)->RegisterNatives(env, cls, natives, sizeof natives / sizeof *natives) != 0) {
        (*env)->ExceptionClear(env);
        fprintf(stderr, "WEBVIEW the runtime's NativeWebViewHost does not match; WebViews stay off\n");
        return;
    }
    webHostClass = (*env)->NewGlobalRef(env, cls);
    webHostEvent = event;
}

// Start

// Swift finds these with dlsym on the main executable (LocalExtensionJVM). Release builds dead-strip functions nothing
// references, which hid the VM from them; `used` keeps them and default visibility exports them.

YORIN_JVM_EXPORT char *yorin_jvm_start(const char *home, const char *classPath, const char *dataDir, const char *tmpDir,
                      const char *userAgent, int64_t heapMegabytes) {
    pthread_mutex_lock(&startLock);
    if (vm) { pthread_mutex_unlock(&startLock); return NULL; }
    // java.home defaults to <executable dir>/lib on iOS (the runtime bundled in Yorin Dev); a downloaded runtime
    // lives in Application Support, and the VM reads it from JAVA_HOME_IOS (tools/ios-runtime/openjdk-ios-zero.patch).
    if (home && *home) setenv("JAVA_HOME_IOS", home, 1); else unsetenv("JAVA_HOME_IOS");
    // The class path names every jar by its full path (about 80 jars with Yorin Server's CloudStream engine): sized
    // to fit, freed once the VM has copied its options.
    char *cp = NULL, heap[32], tmp[2048], user[2048], cpus[48];
    if (asprintf(&cp, "-Djava.class.path=%s", classPath ? classPath : "") < 0) {
        pthread_mutex_unlock(&startLock);
        return copy("could not build the class path");
    }
    snprintf(heap, sizeof heap, "-Xmx%lldm", (long long)(heapMegabytes > 0 ? heapMegabytes : 160));
    // The VM's own count of processors on iOS can be 1, which leaves extension conversion on one core: tell it how
    // many the device really has (6 on recent iPhones). Conversion uses up to 4 of them.
    long online = sysconf(_SC_NPROCESSORS_ONLN);
    snprintf(cpus, sizeof cpus, "-XX:ActiveProcessorCount=%ld", online > 0 ? online : 1);
    snprintf(tmp, sizeof tmp, "-Djava.io.tmpdir=%s", tmpDir);
    snprintf(user, sizeof user, "-Duser.home=%s", dataDir);
    JavaVMOption options[] = {
        {heap}, {cpus}, {"-XX:+UseSerialGC"}, {"-Xss2m"}, {"-Xrs"}, {cp}, {tmp}, {user},
        {"-Dfile.encoding=UTF-8"}, {"-Djava.awt.headless=true"},
        // The engine converts extensions with the app's converter first (ExternalConverter), when the app has one.
        {externalConverter ? "-Dyorin.externalConverter=true" : "-Dyorin.externalConverter=false"},
        // Extensions are Android dex converted to JVM classes; ART never runs the JVM verifier on them, and its type
        // inference rejects some correct converted code ("VerifyError: Bad type on operand stack", e.g. a class whose
        // constructor R8 removed). The JDK's own classes (boot loader) are still verified; app and extension classes
        // load as on Android.
        // YORIN_JVM_VERIFY=1 keeps it on (to compare).
        {"-XX:+UnlockDiagnosticVMOptions"},
        {getenv("YORIN_JVM_VERIFY") ? "-XX:+BytecodeVerificationRemote" : "-XX:-BytecodeVerificationRemote"},
    };
    JavaVMInitArgs args = {JNI_VERSION_21, sizeof options / sizeof *options, options, JNI_FALSE};
    JNIEnv *env;
    double t0 = now();
    jint r = JNI_CreateJavaVM(&vm, (void **)&env, &args);
    createMs = now() - t0;
    free(cp);
    // The VM installs its own handlers for SIGPIPE and SIGXFSZ. iOS sends SIGPIPE to the whole process when any
    // thread writes to a closed connection (the local engine server, a stream cut off mid-read), so it can land on
    // the main thread, and the Zero VM's handler then calls os::Posix::ucontext_get_pc, which Zero does not support:
    // the app aborts (crash reports 2026-12-18, JVM_handle_bsd_signal on the main thread). Ignored, the write just
    // fails with EPIPE, which Java and the app already handle. Nothing in the VM relies on either signal.
    signal(SIGPIPE, SIG_IGN);
    signal(SIGXFSZ, SIG_IGN);
    if (r != JNI_OK) {
        vm = NULL;
        pthread_mutex_unlock(&startLock);
        char *out;
        asprintf(&out, "JNI_CreateJavaVM failed (%d)", r);
        return out;
    }
    char *failure = NULL;
    jclass http = (*env)->FindClass(env, "app/yorin/extensionhost/ios/NativeHostHttp");
    JNINativeMethod natives[] = {{"execute0", "(Ljava/lang/String;Ljava/lang/String;[Ljava/lang/String;[BJ)[Ljava/lang/Object;", (void *)execute0}};
    jclass host = http ? (*env)->FindClass(env, "app/yorin/extensionhost/ios/IosHost") : NULL;
    if (!http || !host || (*env)->RegisterNatives(env, http, natives, 1) != 0) {
        failure = describe(env);
    } else {
        registerWebViewHost(env);
        hostClass = (*env)->NewGlobalRef(env, host);
        callMethod = (*env)->GetStaticMethodID(env, host, "call", "(Ljava/lang/String;Ljava/lang/String;)Ljava/lang/String;");
        jmethodID start = (*env)->GetStaticMethodID(env, host, "start", "(Ljava/lang/String;Ljava/lang/String;)V");
        double t1 = now();
        (*env)->CallStaticVoidMethod(env, host, start, (*env)->NewStringUTF(env, dataDir),
                                     (*env)->NewStringUTF(env, userAgent ? userAgent : ""));
        hostMs = now() - t1;
        if ((*env)->ExceptionCheck(env)) failure = describe(env);
    }
    if (!failure && externalConverter) {
        // Only the engine's classes have it (a downloaded runtime may be older): then the engine converts by itself.
        jclass external = (*env)->FindClass(env, "app/yorin/extensionhost/ExternalConverter");
        JNINativeMethod method = {"convert", "([B)[B", (void *)convertExternal0};
        if (!external || (*env)->RegisterNatives(env, external, &method, 1) != 0) {
            (*env)->ExceptionClear(env);
            fprintf(stderr, "WASMCONV the engine has no ExternalConverter; not registered\n");
        } else {
            fprintf(stderr, "WASMCONV registered ExternalConverter.convert\n");
        }
        fflush(stderr);
    }
    // The creating thread stays attached (it is the VM's main thread); calls run on threads of their own.
    pthread_mutex_unlock(&startLock);
    return failure;
}

// Calls

typedef struct { const char *method, *json; char *answer; } Call;

static void *runCall(void *arg) {
    Call *call = arg;
    JNIEnv *env;
    JavaVMAttachArgs attach = {JNI_VERSION_21, "extension-call", NULL};
    if ((*vm)->AttachCurrentThreadAsDaemon(vm, (void **)&env, &attach) != JNI_OK) {
        call->answer = copy("{\"error\":{\"code\":\"failed\",\"message\":\"could not attach to the VM\"}}");
        return NULL;
    }
    // Java's "modified UTF-8" differs from UTF-8 for emoji: go through NSString both ways.
    jstring method = jString(env, @(call->method));
    jstring json = jString(env, [NSString stringWithUTF8String:call->json] ?: @"{}");
    jstring answer = (*env)->CallStaticObjectMethod(env, hostClass, callMethod, method, json);
    if ((*env)->ExceptionCheck(env) || !answer) {
        char *error = describe(env);
        NSDictionary *wrapped = @{@"error": @{@"code": @"failed", @"message": @(error)}};
        free(error);
        NSData *data = [NSJSONSerialization dataWithJSONObject:wrapped options:0 error:nil];
        call->answer = copy([[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding].UTF8String);
    } else {
        call->answer = copy(nsString(env, answer).UTF8String);
    }
    (*vm)->DetachCurrentThread(vm);
    return NULL;
}

YORIN_JVM_EXPORT char *yorin_jvm_call(const char *method, const char *json) {
    if (!vm || !callMethod) return copy("{\"error\":{\"code\":\"notStarted\",\"message\":\"the extension host is not running\"}}");
    Call call = {method, json, NULL};
    pthread_attr_t attr;
    pthread_attr_init(&attr);
    // The interpreter (Zero) uses the native stack for every Java frame: give calls room.
    pthread_attr_setstacksize(&attr, 16 << 20);
    pthread_t thread;
    if (pthread_create(&thread, &attr, runCall, &call) != 0) {
        pthread_attr_destroy(&attr);
        return copy("{\"error\":{\"code\":\"failed\",\"message\":\"could not start a thread\"}}");
    }
    pthread_attr_destroy(&attr);
    pthread_join(thread, NULL);
    return call.answer;
}

typedef struct { const char *cls; int argc; const char **argv; int status; } Main;

static void *runMain(void *arg) {
    Main *m = arg;
    JNIEnv *env;
    if ((*vm)->AttachCurrentThread(vm, (void **)&env, NULL) != JNI_OK) { m->status = 1; return NULL; }
    jclass cls = (*env)->FindClass(env, m->cls);
    jmethodID main = cls ? (*env)->GetStaticMethodID(env, cls, "main", "([Ljava/lang/String;)V") : NULL;
    if (!main) { (*env)->ExceptionDescribe(env); m->status = 2; (*vm)->DetachCurrentThread(vm); return NULL; }
    jobjectArray args = (*env)->NewObjectArray(env, m->argc, (*env)->FindClass(env, "java/lang/String"), NULL);
    for (int i = 0; i < m->argc; i++) (*env)->SetObjectArrayElement(env, args, i, (*env)->NewStringUTF(env, m->argv[i]));
    (*env)->CallStaticVoidMethod(env, cls, main, args);
    if ((*env)->ExceptionCheck(env)) { (*env)->ExceptionDescribe(env); m->status = 3; }
    (*vm)->DetachCurrentThread(vm);
    return NULL;
}

YORIN_JVM_EXPORT int yorin_jvm_run_main(const char *cls, int argc, const char **argv) {
    if (!vm) return -1;
    Main m = {cls, argc, argv, 0};
    pthread_attr_t attr;
    pthread_attr_init(&attr);
    pthread_attr_setstacksize(&attr, 16 << 20);
    pthread_t thread;
    pthread_create(&thread, &attr, runMain, &m);
    pthread_attr_destroy(&attr);
    pthread_join(thread, NULL);
    return m.status;
}

YORIN_JVM_EXPORT double yorin_jvm_create_ms(void) { return createMs; }
YORIN_JVM_EXPORT double yorin_jvm_host_ms(void) { return hostMs; }

#endif
