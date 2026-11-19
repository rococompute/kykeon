/* fetch HOST [PORT]: resolve with getaddrinfo, connect, GET /, print the status line. */
#include <stdio.h>
#include <string.h>
#include <netdb.h>
#include <unistd.h>
#include <sys/socket.h>
#include <arpa/inet.h>
int main(int argc, char **argv) {
  const char *host = argc > 1 ? argv[1] : "example.com", *port = argc > 2 ? argv[2] : "80";
  struct addrinfo hints = {0}, *res;
  hints.ai_family = AF_INET; hints.ai_socktype = SOCK_STREAM;
  int e = getaddrinfo(host, port, &hints, &res);
  if (e) { printf("getaddrinfo: %s\n", gai_strerror(e)); return 1; }
  char ip[64]; inet_ntop(AF_INET, &((struct sockaddr_in *)res->ai_addr)->sin_addr, ip, sizeof ip);
  printf("resolved %s -> %s\n", host, ip);
  int s = socket(AF_INET, SOCK_STREAM, 0);
  if (connect(s, res->ai_addr, res->ai_addrlen)) { perror("connect"); return 1; }
  char req[256]; snprintf(req, sizeof req, "GET / HTTP/1.0\r\nHost: %s\r\n\r\n", host);
  write(s, req, strlen(req));
  char buf[4096]; int n = read(s, buf, sizeof buf - 1);
  if (n <= 0) { perror("read"); return 1; }
  buf[n] = 0; char *nl = strchr(buf, '\r'); if (nl) *nl = 0;
  printf("%s\n", buf);
  return 0;
}
