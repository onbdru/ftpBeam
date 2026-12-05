#include "CurlHelpers.h"
#include <pthread.h>

static pthread_once_t ftpbeam_curl_once = PTHREAD_ONCE_INIT;

static void ftpbeam_curl_do_init(void) {
    curl_global_init(CURL_GLOBAL_DEFAULT);
}

void ftpbeam_curl_global_init(void) {
    pthread_once(&ftpbeam_curl_once, ftpbeam_curl_do_init);
}

CURLcode ftpbeam_curl_setopt_string(CURL *curl, CURLoption option, const char *value) {
    return curl_easy_setopt(curl, option, value);
}

CURLcode ftpbeam_curl_setopt_long(CURL *curl, CURLoption option, long value) {
    return curl_easy_setopt(curl, option, value);
}

CURLcode ftpbeam_curl_setopt_int64(CURL *curl, CURLoption option, curl_off_t value) {
    return curl_easy_setopt(curl, option, value);
}

CURLcode ftpbeam_curl_setopt_ptr(CURL *curl, CURLoption option, void *value) {
    return curl_easy_setopt(curl, option, value);
}

CURLcode ftpbeam_curl_setopt_slist(CURL *curl, CURLoption option, struct curl_slist *value) {
    return curl_easy_setopt(curl, option, value);
}

CURLcode ftpbeam_curl_setopt_write_cb(CURL *curl, curl_write_callback cb) {
    return curl_easy_setopt(curl, CURLOPT_WRITEFUNCTION, cb);
}

CURLcode ftpbeam_curl_setopt_read_cb(CURL *curl, curl_read_callback cb) {
    return curl_easy_setopt(curl, CURLOPT_READFUNCTION, cb);
}

CURLcode ftpbeam_curl_setopt_xferinfo_cb(CURL *curl, curl_xferinfo_callback cb) {
    return curl_easy_setopt(curl, CURLOPT_XFERINFOFUNCTION, cb);
}

CURLcode ftpbeam_curl_getinfo_long(CURL *curl, CURLINFO info, long *out_value) {
    return curl_easy_getinfo(curl, info, out_value);
}

CURLcode ftpbeam_curl_getinfo_string(CURL *curl, CURLINFO info, const char **out_value) {
    return curl_easy_getinfo(curl, info, out_value);
}

CURLcode ftpbeam_curl_getinfo_certinfo(CURL *curl, struct curl_certinfo **out_value) {
    return curl_easy_getinfo(curl, CURLINFO_CERTINFO, out_value);
}
