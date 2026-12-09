#ifndef SAKURA_SIGNER_H
#define SAKURA_SIGNER_H

/// Receives a JSON event. May return a malloc'ed, NUL-terminated answer (the library frees it) or NULL.
/// Called from background threads.
typedef char *(*sakura_signer_callback)(void *context, const char *event);

/// Signs the IPA named in the JSON request and installs it on this device. Blocks until done.
/// Returns NULL on success, otherwise an error message to release with sakura_signer_free.
char *sakura_signer_run(const char *request, sakura_signer_callback callback, void *context);

/// Copies Apple's two anisette libraries out of a downloaded Apple Music APK into a directory.
/// Returns NULL on success, otherwise an error message to release with sakura_signer_free.
char *sakura_signer_extract_libraries(const char *apk_path, const char *directory);

void sakura_signer_free(char *message);

#endif
