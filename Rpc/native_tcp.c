#include <moonbit.h>
#include <stdint.h>
#include <string.h>

#ifdef _WIN32
#include <winsock2.h>
#include <ws2tcpip.h>
#ifdef _MSC_VER
/* MSVC and clang-cl: link Winsock without a consumer-side ws2_32.lib flag. */
#pragma comment(lib, "ws2_32.lib")
#endif

static int devtools_wsa_init(void) {
  static int inited = 0;
  if (!inited) {
    WSADATA wsa;
    if (WSAStartup(MAKEWORD(2, 2), &wsa) != 0) {
      return -1;
    }
    inited = 1;
  }
  return 0;
}

static int devtools_set_nonblock_nodelay(SOCKET fd) {
  u_long mode = 1;
  if (ioctlsocket(fd, FIONBIO, &mode) != 0) {
    return -1;
  }
  BOOL one = 1;
  setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, (const char *)&one, sizeof(one));
  return 0;
}

static void devtools_copy_host(moonbit_bytes_t host_b, int32_t host_len, char *out, size_t cap) {
  size_t n = host_len > 0 ? (size_t)host_len : 0;
  if (n >= cap) n = cap - 1;
  if (host_b && n > 0) {
    memcpy(out, host_b, n);
  }
  out[n] = '\0';
  if (out[0] == '\0' || strcmp(out, "localhost") == 0) {
    strcpy(out, "127.0.0.1");
  }
}

MOONBIT_FFI_EXPORT int32_t devtools_tcp_listen(moonbit_bytes_t host_b, int32_t host_len, int32_t port) {
  if (devtools_wsa_init() != 0) return -2;
  char h[256];
  devtools_copy_host(host_b, host_len, h, sizeof(h));
  struct sockaddr_in addr;
  memset(&addr, 0, sizeof(addr));
  addr.sin_family = AF_INET;
  addr.sin_port = htons((uint16_t)port);
  if (inet_pton(AF_INET, h, &addr.sin_addr) != 1) return -2;
  SOCKET fd = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
  if (fd == INVALID_SOCKET) return -2;
  BOOL one = 1;
  setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, (const char *)&one, sizeof(one));
  if (devtools_set_nonblock_nodelay(fd) != 0) {
    closesocket(fd);
    return -2;
  }
  if (bind(fd, (struct sockaddr *)&addr, sizeof(addr)) != 0 || listen(fd, 64) != 0) {
    closesocket(fd);
    return -2 - (int32_t)WSAGetLastError();
  }
  return (int32_t)fd;
}

MOONBIT_FFI_EXPORT int32_t devtools_tcp_local_port(int32_t fd) {
  if (fd < 0) return -1;
  struct sockaddr_in addr;
  int len = (int)sizeof(addr);
  if (getsockname((SOCKET)fd, (struct sockaddr *)&addr, &len) != 0) return -1;
  return (int32_t)ntohs(addr.sin_port);
}

MOONBIT_FFI_EXPORT int32_t devtools_tcp_accept(int32_t fd) {
  if (fd < 0) return -2;
  SOCKET c = accept((SOCKET)fd, NULL, NULL);
  if (c == INVALID_SOCKET) {
    int err = WSAGetLastError();
    if (err == WSAEWOULDBLOCK) return -1;
    return -2 - err;
  }
  devtools_set_nonblock_nodelay(c);
  return (int32_t)c;
}

MOONBIT_FFI_EXPORT int32_t devtools_tcp_connect(moonbit_bytes_t host_b, int32_t host_len, int32_t port) {
  if (devtools_wsa_init() != 0) return -2;
  char h[256];
  devtools_copy_host(host_b, host_len, h, sizeof(h));
  struct sockaddr_in addr;
  memset(&addr, 0, sizeof(addr));
  addr.sin_family = AF_INET;
  addr.sin_port = htons((uint16_t)port);
  if (inet_pton(AF_INET, h, &addr.sin_addr) != 1) return -2;
  SOCKET fd = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
  if (fd == INVALID_SOCKET) return -2;
  if (devtools_set_nonblock_nodelay(fd) != 0) {
    closesocket(fd);
    return -2;
  }
  if (connect(fd, (struct sockaddr *)&addr, sizeof(addr)) != 0) {
    int err = WSAGetLastError();
    if (err != WSAEWOULDBLOCK) {
      closesocket(fd);
      return -2 - err;
    }
  }
  return (int32_t)fd;
}

/* State of a non-blocking connect() once send()/recv() report WSAENOTCONN:
 * Winsock keeps returning WSAENOTCONN both while the handshake is pending and
 * after it failed (e.g. a refused connect), so the only way to tell them
 * apart is select(): a failed connect is signalled in exceptfds with the
 * error in SO_ERROR, a completed one in writefds. Returns 0 while pending,
 * 1 once connected, or -(error) after a failure. */
static int devtools_connect_state(SOCKET fd) {
  fd_set wfds, efds;
  FD_ZERO(&wfds);
  FD_ZERO(&efds);
  FD_SET(fd, &wfds);
  FD_SET(fd, &efds);
  struct timeval tv;
  tv.tv_sec = 0;
  tv.tv_usec = 0;
  int r = select(0, NULL, &wfds, &efds, &tv);
  if (r == SOCKET_ERROR) {
    int e = WSAGetLastError();
    return -(e > 0 ? e : 1);
  }
  if (r == 0) return 0;
  int so_err = 0;
  int slen = (int)sizeof(so_err);
  if (getsockopt(fd, SOL_SOCKET, SO_ERROR, (char *)&so_err, &slen) != 0) {
    int e = WSAGetLastError();
    return -(e > 0 ? e : 1);
  }
  if (so_err != 0) return -so_err;
  if (FD_ISSET(fd, &efds)) return -WSAECONNREFUSED;
  return 1;
}

/* Map WSAENOTCONN from send()/recv(): -1 (retry) while the connect is still
 * pending or has just completed, -2 - error once it failed. */
static int32_t devtools_notconn_result(SOCKET fd) {
  int st = devtools_connect_state(fd);
  if (st >= 0) return -1;
  return -2 + st;
}

MOONBIT_FFI_EXPORT int32_t devtools_tcp_write(int32_t fd, moonbit_bytes_t buf, int32_t offset, int32_t len) {
  if (fd < 0 || !buf || offset < 0 || len < 0) return -2;
  if (len == 0) return 0;
  int n = send((SOCKET)fd, (const char *)buf + offset, len, 0);
  if (n >= 0) return (int32_t)n;
  int err = WSAGetLastError();
  if (err == WSAEWOULDBLOCK) return -1;
  if (err == WSAENOTCONN) return devtools_notconn_result((SOCKET)fd);
  return -2 - err;
}

MOONBIT_FFI_EXPORT int32_t devtools_tcp_read(int32_t fd, moonbit_bytes_t out, int32_t cap) {
  if (fd < 0 || !out || cap <= 0) return -2;
  int n = recv((SOCKET)fd, (char *)out, cap, 0);
  if (n > 0) return (int32_t)n;
  if (n == 0) return 0;
  int err = WSAGetLastError();
  if (err == WSAEWOULDBLOCK) return -1;
  if (err == WSAENOTCONN) return devtools_notconn_result((SOCKET)fd);
  return -2 - err;
}

MOONBIT_FFI_EXPORT void devtools_tcp_shutdown_write(int32_t fd) {
  if (fd >= 0) shutdown((SOCKET)fd, SD_SEND);
}

MOONBIT_FFI_EXPORT void devtools_tcp_close(int32_t fd) {
  if (fd >= 0) closesocket((SOCKET)fd);
}

#else

#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <sys/socket.h>
#include <sys/types.h>
#include <unistd.h>

static int devtools_set_nonblock_nodelay(int fd) {
  int flags = fcntl(fd, F_GETFL, 0);
  if (flags < 0) return -1;
  if (fcntl(fd, F_SETFL, flags | O_NONBLOCK) < 0) return -1;
  int one = 1;
  setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &one, sizeof(one));
#ifdef SO_NOSIGPIPE
  setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof(one));
#endif
  return 0;
}

static void devtools_copy_host(moonbit_bytes_t host_b, int32_t host_len, char *out, size_t cap) {
  size_t n = host_len > 0 ? (size_t)host_len : 0;
  if (n >= cap) n = cap - 1;
  if (host_b && n > 0) {
    memcpy(out, host_b, n);
  }
  out[n] = '\0';
  if (out[0] == '\0' || strcmp(out, "localhost") == 0) {
    strcpy(out, "127.0.0.1");
  }
}

MOONBIT_FFI_EXPORT int32_t devtools_tcp_listen(moonbit_bytes_t host_b, int32_t host_len, int32_t port) {
  char h[256];
  devtools_copy_host(host_b, host_len, h, sizeof(h));
  struct sockaddr_in addr;
  memset(&addr, 0, sizeof(addr));
  addr.sin_family = AF_INET;
  addr.sin_port = htons((uint16_t)port);
  if (inet_pton(AF_INET, h, &addr.sin_addr) != 1) return -2;

  int fd = socket(AF_INET, SOCK_STREAM, 0);
  if (fd < 0) return -2 - errno;
  int one = 1;
  setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));
  if (devtools_set_nonblock_nodelay(fd) != 0) {
    int e = errno;
    close(fd);
    return -2 - e;
  }
  if (bind(fd, (struct sockaddr *)&addr, sizeof(addr)) != 0 || listen(fd, 64) != 0) {
    int e = errno;
    close(fd);
    return -2 - e;
  }
  return (int32_t)fd;
}

MOONBIT_FFI_EXPORT int32_t devtools_tcp_local_port(int32_t fd) {
  if (fd < 0) return -1;
  struct sockaddr_in addr;
  socklen_t len = (socklen_t)sizeof(addr);
  if (getsockname(fd, (struct sockaddr *)&addr, &len) != 0) return -1;
  return (int32_t)ntohs(addr.sin_port);
}

MOONBIT_FFI_EXPORT int32_t devtools_tcp_accept(int32_t fd) {
  if (fd < 0) return -2;
  int c = accept(fd, NULL, NULL);
  if (c < 0) {
    if (errno == EAGAIN || errno == EWOULDBLOCK) return -1;
    return -2 - errno;
  }
  devtools_set_nonblock_nodelay(c);
  return (int32_t)c;
}

MOONBIT_FFI_EXPORT int32_t devtools_tcp_connect(moonbit_bytes_t host_b, int32_t host_len, int32_t port) {
  char h[256];
  devtools_copy_host(host_b, host_len, h, sizeof(h));
  struct sockaddr_in addr;
  memset(&addr, 0, sizeof(addr));
  addr.sin_family = AF_INET;
  addr.sin_port = htons((uint16_t)port);
  if (inet_pton(AF_INET, h, &addr.sin_addr) != 1) return -2;

  int fd = socket(AF_INET, SOCK_STREAM, 0);
  if (fd < 0) return -2 - errno;
  if (devtools_set_nonblock_nodelay(fd) != 0) {
    int e = errno;
    close(fd);
    return -2 - e;
  }
  if (connect(fd, (struct sockaddr *)&addr, sizeof(addr)) != 0) {
    if (errno != EINPROGRESS) {
      int e = errno;
      close(fd);
      return -2 - e;
    }
  }
  return (int32_t)fd;
}

MOONBIT_FFI_EXPORT int32_t devtools_tcp_write(int32_t fd, moonbit_bytes_t buf, int32_t offset, int32_t len) {
  if (fd < 0 || !buf || offset < 0 || len < 0) return -2;
  if (len == 0) return 0;
  int flags = 0;
#ifdef MSG_NOSIGNAL
  flags = MSG_NOSIGNAL;
#endif
  ssize_t n = send(fd, (const uint8_t *)buf + offset, (size_t)len, flags);
  if (n >= 0) return (int32_t)n;
  int e = errno;
  if (e == EAGAIN || e == EWOULDBLOCK || e == EINPROGRESS) return -1;
  if (e == ENOTCONN) {
    int so_err = 0;
    socklen_t slen = (socklen_t)sizeof(so_err);
    if (getsockopt(fd, SOL_SOCKET, SO_ERROR, &so_err, &slen) == 0) {
      if (so_err == 0) return -1;
      return -2 - so_err;
    }
  }
  return -2 - e;
}

MOONBIT_FFI_EXPORT int32_t devtools_tcp_read(int32_t fd, moonbit_bytes_t out, int32_t cap) {
  if (fd < 0 || !out || cap <= 0) return -2;
  ssize_t n = recv(fd, (uint8_t *)out, (size_t)cap, 0);
  if (n > 0) return (int32_t)n;
  if (n == 0) return 0;
  int e = errno;
  if (e == EAGAIN || e == EWOULDBLOCK) return -1;
  if (e == ENOTCONN) {
    /* Pending non-blocking connect: retry; a failed one reports SO_ERROR. */
    int so_err = 0;
    socklen_t slen = (socklen_t)sizeof(so_err);
    if (getsockopt(fd, SOL_SOCKET, SO_ERROR, &so_err, &slen) == 0) {
      if (so_err == 0) return -1;
      return -2 - so_err;
    }
  }
  return -2 - e;
}

MOONBIT_FFI_EXPORT void devtools_tcp_shutdown_write(int32_t fd) {
  if (fd >= 0) shutdown(fd, SHUT_WR);
}

MOONBIT_FFI_EXPORT void devtools_tcp_close(int32_t fd) {
  if (fd >= 0) close(fd);
}

#endif
