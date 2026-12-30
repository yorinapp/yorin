// A thin JNI layer over the Discord Social SDK's C++ client (docs/discord-presence.md): rich presence, and the
// OAuth2 + PKCE sign-in as a public client. Every call comes on the main thread, and the SDK's callbacks run inside
// runCallbacks() on that same thread, so nothing here locks.
#include <android/log.h>
#include <jni.h>

#include <memory>
#include <string>
#include <utility>

// The header-only C++ wrapper is compiled in exactly one file, this one.
#define DISCORDPP_IMPLEMENTATION
#include "discordpp.h"

namespace {

constexpr const char* kTag = "YorinDiscord";

JavaVM* gVm = nullptr;
jobject gListener = nullptr;
jmethodID mStatus, mUser, mTokens, mAuthFailed, mPresenceFailed, mTokenExpiring;

std::unique_ptr<discordpp::Client> gClient;
uint64_t gApplicationId = 0;
std::string gVerifier;

JNIEnv* env() {
    JNIEnv* e = nullptr;
    if (gVm->GetEnv(reinterpret_cast<void**>(&e), JNI_VERSION_1_6) == JNI_EDETACHED) {
        gVm->AttachCurrentThread(&e, nullptr);
    }
    return e;
}

std::string str(JNIEnv* e, jstring s) {
    if (s == nullptr) return {};
    const char* chars = e->GetStringUTFChars(s, nullptr);
    std::string out(chars);
    e->ReleaseStringUTFChars(s, chars);
    return out;
}

jstring jstr(JNIEnv* e, const std::string& s) { return e->NewStringUTF(s.c_str()); }

std::optional<std::string> opt(JNIEnv* e, jstring s) {
    if (s == nullptr) return std::nullopt;
    return str(e, s);
}

void refreshUser() {
    if (!gClient) return;
    auto user = gClient->GetCurrentUserV2();
    if (!user) return;
    JNIEnv* e = env();
    std::string name = user->DisplayName();
    e->CallVoidMethod(gListener, mUser, jstr(e, name));
}

void tokens(const discordpp::ClientResult& result, const std::string& access, const std::string& refresh,
            int32_t expiresIn) {
    JNIEnv* e = env();
    if (!result.Successful()) {
        e->CallVoidMethod(gListener, mAuthFailed, jstr(e, result.Error()),
                          static_cast<jboolean>(result.Type() == discordpp::ErrorType::HTTPError &&
                                                !result.Retryable()));
        return;
    }
    e->CallVoidMethod(gListener, mTokens, jstr(e, access), jstr(e, refresh), static_cast<jint>(expiresIn));
}

}  // namespace

extern "C" JNIEXPORT jint JNICALL JNI_OnLoad(JavaVM* vm, void*) {
    gVm = vm;
    return JNI_VERSION_1_6;
}

extern "C" JNIEXPORT void JNICALL Java_mihon_feature_discord_sdk_DiscordNative_create(JNIEnv* e, jclass, jlong appId,
                                                                                      jobject listener) {
    if (gClient) return;
    gApplicationId = static_cast<uint64_t>(appId);
    gListener = e->NewGlobalRef(listener);
    jclass cls = e->GetObjectClass(listener);
    mStatus = e->GetMethodID(cls, "onStatus", "(I)V");
    mUser = e->GetMethodID(cls, "onUser", "(Ljava/lang/String;)V");
    mTokens = e->GetMethodID(cls, "onTokens", "(Ljava/lang/String;Ljava/lang/String;I)V");
    mAuthFailed = e->GetMethodID(cls, "onAuthFailed", "(Ljava/lang/String;Z)V");
    mPresenceFailed = e->GetMethodID(cls, "onPresenceFailed", "(J)V");
    mTokenExpiring = e->GetMethodID(cls, "onTokenExpiring", "()V");

    gClient = std::make_unique<discordpp::Client>();
    gClient->SetApplicationId(gApplicationId);
    gClient->AddLogCallback(
        [](std::string message, discordpp::LoggingSeverity severity) {
            __android_log_print(severity >= discordpp::LoggingSeverity::Warning ? ANDROID_LOG_WARN : ANDROID_LOG_DEBUG,
                                kTag, "%s", message.c_str());
        },
        discordpp::LoggingSeverity::Warning);
    gClient->SetStatusChangedCallback([](discordpp::Client::Status status, discordpp::Client::Error, int32_t) {
        JNIEnv* en = env();
        en->CallVoidMethod(gListener, mStatus, static_cast<jint>(status));
        if (status == discordpp::Client::Status::Ready) refreshUser();
    });
    gClient->SetTokenExpirationCallback([]() { env()->CallVoidMethod(gListener, mTokenExpiring); });
}

extern "C" JNIEXPORT void JNICALL Java_mihon_feature_discord_sdk_DiscordNative_destroy(JNIEnv* e, jclass) {
    gClient.reset();
    if (gListener != nullptr) {
        e->DeleteGlobalRef(gListener);
        gListener = nullptr;
    }
}

extern "C" JNIEXPORT void JNICALL Java_mihon_feature_discord_sdk_DiscordNative_runCallbacks(JNIEnv*, jclass) {
    if (gClient) discordpp::RunCallbacks();
}

extern "C" JNIEXPORT void JNICALL Java_mihon_feature_discord_sdk_DiscordNative_setPresence(
    JNIEnv* e, jclass, jboolean watching, jstring details, jstring state, jlong startMs, jlong endMs,
    jstring largeImage, jstring largeText, jstring smallImage, jstring smallText, jstring button1Label,
    jstring button1Url, jstring button2Label, jstring button2Url) {
    if (!gClient) return;
    discordpp::Activity activity;
    activity.SetType(watching ? discordpp::ActivityTypes::Watching : discordpp::ActivityTypes::Playing);
    if (watching) activity.SetStatusDisplayType(discordpp::StatusDisplayTypes::Details);
    activity.SetDetails(opt(e, details));
    activity.SetState(opt(e, state));

    discordpp::ActivityAssets assets;
    assets.SetLargeImage(opt(e, largeImage));
    assets.SetLargeText(opt(e, largeText));
    assets.SetSmallImage(opt(e, smallImage));
    assets.SetSmallText(opt(e, smallText));
    activity.SetAssets(assets);

    if (startMs > 0) {
        discordpp::ActivityTimestamps timestamps;
        timestamps.SetStart(static_cast<uint64_t>(startMs));
        if (endMs > 0) timestamps.SetEnd(static_cast<uint64_t>(endMs));
        activity.SetTimestamps(timestamps);
    }
    // The activity is the profile's own: no party, no secrets, nobody to invite.
    for (auto [label, url] : {std::pair{button1Label, button1Url}, std::pair{button2Label, button2Url}}) {
        if (label == nullptr || url == nullptr) continue;
        discordpp::ActivityButton button;
        button.SetLabel(str(e, label));
        button.SetUrl(str(e, url));
        activity.AddButton(button);
    }
    gClient->UpdateRichPresence(std::move(activity), [](discordpp::ClientResult result) {
        if (result.Successful()) return;
        __android_log_print(ANDROID_LOG_WARN, kTag, "presence: %s", result.ToString().c_str());
        JNIEnv* en = env();
        en->CallVoidMethod(gListener, mPresenceFailed,
                           static_cast<jlong>(result.RetryAfter() > 0 ? result.RetryAfter() * 1000 : 0));
    });
}

extern "C" JNIEXPORT void JNICALL Java_mihon_feature_discord_sdk_DiscordNative_clearPresence(JNIEnv*, jclass) {
    if (gClient) gClient->ClearRichPresence();
}

// Sign in: the SDK opens Discord (or the browser) and returns a code, which is exchanged for tokens with the PKCE
// verifier. A public client: there is no secret anywhere in this app.
extern "C" JNIEXPORT void JNICALL Java_mihon_feature_discord_sdk_DiscordNative_authorize(JNIEnv*, jclass) {
    if (!gClient) return;
    auto verifier = gClient->CreateAuthorizationCodeVerifier();
    gVerifier = verifier.Verifier();
    discordpp::AuthorizationArgs args;
    args.SetClientId(gApplicationId);
    args.SetScopes(discordpp::Client::GetDefaultPresenceScopes());
    args.SetCodeChallenge(verifier.Challenge());
    gClient->Authorize(args, [](discordpp::ClientResult result, std::string code, std::string redirectUri) {
        if (!result.Successful()) {
            JNIEnv* en = env();
            en->CallVoidMethod(gListener, mAuthFailed, jstr(en, result.Error()), static_cast<jboolean>(false));
            return;
        }
        gClient->GetToken(gApplicationId, code, gVerifier, redirectUri,
                          [](discordpp::ClientResult r, std::string access, std::string refresh,
                             discordpp::AuthorizationTokenType, int32_t expiresIn, std::string) {
                              tokens(r, access, refresh, expiresIn);
                          });
    });
}

extern "C" JNIEXPORT void JNICALL Java_mihon_feature_discord_sdk_DiscordNative_refresh(JNIEnv* e, jclass,
                                                                                       jstring refreshToken) {
    if (!gClient) return;
    gClient->RefreshToken(gApplicationId, str(e, refreshToken),
                          [](discordpp::ClientResult r, std::string access, std::string refresh,
                             discordpp::AuthorizationTokenType, int32_t expiresIn, std::string) {
                              tokens(r, access, refresh, expiresIn);
                          });
}

extern "C" JNIEXPORT void JNICALL Java_mihon_feature_discord_sdk_DiscordNative_connect(JNIEnv* e, jclass,
                                                                                       jstring accessToken) {
    if (!gClient) return;
    gClient->UpdateToken(discordpp::AuthorizationTokenType::Bearer, str(e, accessToken),
                         [](discordpp::ClientResult result) {
                             if (result.Successful() && gClient) {
                                 gClient->Connect();
                             } else {
                                 JNIEnv* en = env();
                                 en->CallVoidMethod(gListener, mAuthFailed, jstr(en, result.Error()),
                                                    static_cast<jboolean>(false));
                             }
                         });
}

extern "C" JNIEXPORT void JNICALL Java_mihon_feature_discord_sdk_DiscordNative_disconnect(JNIEnv*, jclass) {
    if (gClient) gClient->Disconnect();
}

extern "C" JNIEXPORT void JNICALL Java_mihon_feature_discord_sdk_DiscordNative_revoke(JNIEnv* e, jclass,
                                                                                      jstring accessToken) {
    if (!gClient) return;
    gClient->RevokeToken(gApplicationId, str(e, accessToken), [](discordpp::ClientResult) {});
}
