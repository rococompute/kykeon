#define _GNU_SOURCE
#include <fcntl.h>
#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>
static uint64_t ns(void){struct timespec t;if(clock_gettime(CLOCK_MONOTONIC,&t))exit(1);return t.tv_sec*1000000000ULL+t.tv_nsec;}
int main(void){
 const char *paths[]={"/opt/chromium/resources.pak","/lib/aarch64-linux-gnu/libc.so.6"};
 for(unsigned k=0;k<2;k++){
  int fd=open(paths[k],O_RDONLY);struct stat st;if(fd<0||fstat(fd,&st)||st.st_size<4096)return 1;
  for(int r=0;r<8;r++){
   uint64_t a=ns();const unsigned char *p=mmap(NULL,st.st_size,PROT_READ,MAP_PRIVATE,fd,0);if(p==MAP_FAILED)return 2;
   uint64_t b=ns();volatile unsigned char first=p[0];uint64_t c=ns();unsigned long sum=first;
   for(off_t n=0;n<st.st_size;n+=4096)sum+=p[n];
   __asm__ volatile("" : "+r"(sum));uint64_t d=ns();if(munmap((void*)p,st.st_size))return 3;uint64_t e=ns();
   printf("MAPCOST %u %d %lld %lu %" PRIu64 " %" PRIu64 " %" PRIu64 " %" PRIu64 "\n",k,r,(long long)st.st_size,sum,(uint64_t)(b-a),(uint64_t)(c-b),(uint64_t)(d-c),(uint64_t)(e-d));
  }
  close(fd);
 }puts("END_MAPPING");return 0;
}
