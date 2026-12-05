#ifndef FTPBEAM_CURL_HELPERS_H
#define FTPBEAM_CURL_HELPERS_H

#include <curl/curl.h>

#ifdef __cplusplus
extern "C" {
#endif

void ftpbeam_curl_global_init(void);

CURLcode ftpbeam_curl_setopt_string(CURL *curl, CURLoption option, const char *value);
CURLcode ftpbeam_curl_setopt_long(CURL *curl, CURLoption option, long value);
CURLcode ftpbeam_curl_setopt_int64(CURL *curl, CURLoption option, curl_off_t value);
CURLcode ftpbeam_curl_setopt_ptr(CURL *curl, CURLoption option, void *value);
CURLcode ftpbeam_curl_setopt_slist(CURL *curl, CURLoption option, struct curl_slist *value);
CURLcode ftpbeam_curl_setopt_write_cb(CURL *curl, curl_write_callback cb);
CURLcode ftpbeam_curl_setopt_read_cb(CURL *curl, curl_read_callback cb);
CURLcode ftpbeam_curl_setopt_xferinfo_cb(CURL *curl, curl_xferinfo_callback cb);

CURLcode ftpbeam_curl_getinfo_long(CURL *curl, CURLINFO info, long *out_value);
CURLcode ftpbeam_curl_getinfo_string(CURL *curl, CURLINFO info, const char **out_value);
CURLcode ftpbeam_curl_getinfo_certinfo(CURL *curl, struct curl_certinfo **out_value);

#ifdef __cplusplus
}
#endif

#endif /* FTPBEAM_CURL_HELPERS_H */
