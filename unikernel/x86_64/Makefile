# Build on Linux/x86_64 against a configured and built Solo5 checkout.
SOLO5_CC = $(SOLO5)/toolchain/bin/x86_64-solo5-none-static-cc
ELFTOOL = $(SOLO5)/elftool/solo5-elftool
OUT ?= ../../build/x86_64

all: $(OUT)/linux-abi.hvt

$(OUT):
	mkdir -p $@

$(OUT)/fixture.ld: fixture.ld.S layout.h | $(OUT)
	$(CC) -E -P -x c $< -o $@

$(OUT)/fixture.elf: fixture.S $(OUT)/fixture.ld
	$(CC) -nostdlib -static -Wl,--build-id=none,-T,$(OUT)/fixture.ld -o $@ $<

$(OUT)/fixture.o: $(OUT)/fixture.elf
	cd $(OUT) && objcopy -O binary --only-section=.text fixture.elf fixture.bin && \
	  objcopy -I binary -O elf64-x86-64 -B i386:x86-64 fixture.bin fixture.o

$(OUT)/manifest.c: manifest.json | $(OUT)
	$(ELFTOOL) gen-manifest $< $@

$(OUT)/%.o: %.c layout.h | $(OUT)
	$(SOLO5_CC) -I$(SOLO5)/include -O2 -Wall -Wextra -Werror -c $< -o $@

$(OUT)/entry.o: entry.S layout.h | $(OUT)
	$(SOLO5_CC) -c $< -o $@

$(OUT)/manifest.o: $(OUT)/manifest.c
	$(SOLO5_CC) -I$(SOLO5)/include -c $< -o $@

$(OUT)/linux-abi.hvt: $(OUT)/image.o $(OUT)/cpu.o $(OUT)/entry.o $(OUT)/manifest.o $(OUT)/fixture.o
	$(SOLO5_CC) -z solo5-abi=hvt -Wl,-z,noexecstack $^ -o $@

.PHONY: all

HVT ?= $(SOLO5)/tenders/hvt/solo5-hvt

.PHONY: check
check: $(OUT)/linux-abi.hvt
	$(OUT)/fixture.elf > $(OUT)/native.log
	timeout 10 $(HVT) --mem=64 -- $< > $(OUT)/guest.log 2>&1
	grep -Fx 'Kykeon x86_64: Linux write from user mode' $(OUT)/native.log
	grep -Fx -f $(OUT)/native.log $(OUT)/guest.log

$(OUT)/rootfs_manifest.c: rootfs.json | $(OUT)
	$(ELFTOOL) gen-manifest $< $@

$(OUT)/rootfs_manifest.o: $(OUT)/rootfs_manifest.c
	$(SOLO5_CC) -I$(SOLO5)/include -c $< -o $@

$(OUT)/rootfs.o $(OUT)/syscalls_net.o $(OUT)/process_net.o: rootfs.h
$(OUT)/process.o $(OUT)/memory.o $(OUT)/syscalls.o $(OUT)/memfile.o $(OUT)/ipc.o: ipc.h process.h rootfs.h memfile.h

LOADER_OBJS = $(OUT)/process.o $(OUT)/memory.o $(OUT)/syscalls.o $(OUT)/memfile.o $(OUT)/ipc.o $(OUT)/userns.o $(OUT)/string.o $(OUT)/fault.o $(OUT)/rootfs.o $(OUT)/cpu.o $(OUT)/task_entry.o $(OUT)/rootfs_manifest.o

$(OUT)/browser-loader.hvt: $(LOADER_OBJS)
	$(SOLO5_CC) -z solo5-abi=hvt -Wl,-z,noexecstack $^ -o $@

.PHONY: browser-loader
browser-loader: $(OUT)/browser-loader.hvt

$(OUT)/cpu_virtio.o: cpu.c layout.h | $(OUT)
	$(SOLO5_CC) -DKYKEON_VIRTIO -O2 -Wall -Wextra -Werror -c $< -o $@

$(OUT)/browser-loader.virtio: $(OUT)/process.o $(OUT)/memory.o $(OUT)/syscalls.o $(OUT)/memfile.o $(OUT)/ipc.o $(OUT)/userns.o $(OUT)/string.o $(OUT)/fault.o $(OUT)/rootfs.o $(OUT)/cpu_virtio.o $(OUT)/task_entry.o $(OUT)/rootfs_manifest.o
	$(SOLO5_CC) -z solo5-abi=virtio -Wl,-z,noexecstack $^ -o $@

$(OUT)/task_entry.o: entry.S layout.h
	$(SOLO5_CC) -DKYKEON_TASKS -c $< -o $@

$(OUT)/memory.o $(OUT)/syscalls.o: task.h

.PHONY: check-process
check-process: $(OUT)/browser-loader.virtio
	python3 tests/check-process.py $<

$(OUT)/syscalls.o $(OUT)/userns.o: userns.h

LWIP_FLAGS = -Inet -I$(LWIP)/src/include -I$(SOLO5)/include -O2 -ffreestanding
LWIP_CORE = init def dns inet_chksum ip mem memp netif pbuf raw stats sys tcp tcp_in tcp_out timeouts udp
LWIP_IPV4 = acd dhcp etharp icmp ip4 ip4_addr ip4_frag
LWIP_SOURCES = $(addprefix core/,$(LWIP_CORE)) $(addprefix core/ipv4/,$(LWIP_IPV4)) netif/ethernet
LWIP_OBJS = $(addprefix $(OUT)/lwip/,$(addsuffix .o,$(LWIP_SOURCES)))

$(OUT)/lwip/%.o: $(LWIP)/src/%.c net/lwipopts.h net/arch/cc.h
	@mkdir -p $(@D)
	$(SOLO5_CC) $(LWIP_FLAGS) -c $< -o $@

$(OUT)/network.o: net/network.c net/lwipopts.h net/arch/cc.h | $(OUT)
	$(SOLO5_CC) $(LWIP_FLAGS) -Wall -Wextra -Werror -c $< -o $@

$(OUT)/net_lib.o: net/lib.c net/string.h net/stdlib.h | $(OUT)
	$(SOLO5_CC) $(LWIP_FLAGS) -c $< -o $@

$(OUT)/process_net.o: process.c process.h task.h | $(OUT)
	$(SOLO5_CC) -DKYKEON_NETWORK -I$(SOLO5)/include -O2 -Wall -Wextra -Werror -c $< -o $@

$(OUT)/network_manifest.c: network.json | $(OUT)
	$(ELFTOOL) gen-manifest $< $@

$(OUT)/network_manifest.o: $(OUT)/network_manifest.c
	$(SOLO5_CC) -I$(SOLO5)/include -c $< -o $@

$(OUT)/syscalls_net.o: syscalls.c process.h ipc.h userns.h task.h net/socket.h | $(OUT)
	$(SOLO5_CC) -DKYKEON_NETWORK -I$(SOLO5)/include -O2 -Wall -Wextra -Werror -c $< -o $@

$(OUT)/net_socket.o: net/socket.c net/socket.h net/lwipopts.h | $(OUT)
	$(SOLO5_CC) $(LWIP_FLAGS) -Wall -Wextra -Werror -c $< -o $@

NET_OBJS = $(addprefix $(OUT)/,process_net.o memory.o syscalls_net.o net_socket.o memfile.o ipc.o userns.o string.o fault.o rootfs.o task_entry.o network_manifest.o network.o net_lib.o) $(LWIP_OBJS)
$(OUT)/browser-net.hvt: $(NET_OBJS) $(OUT)/cpu.o
	$(SOLO5_CC) -z solo5-abi=hvt -Wl,-z,noexecstack $^ -o $@
$(OUT)/browser-net.virtio: $(NET_OBJS) $(OUT)/cpu_virtio.o
	$(SOLO5_CC) -z solo5-abi=virtio -Wl,-z,noexecstack $^ -o $@


# Reserve the first GiB of virtual addresses for unmodified ET_EXEC agents.
$(OUT)/agent-offline.hvt: $(LOADER_OBJS)
	$(SOLO5_CC) -z solo5-abi=hvt -z solo5-text-start=0x40000000 -Wl,-z,noexecstack $^ -o $@

$(OUT)/agent.hvt: $(NET_OBJS) $(OUT)/cpu.o
	$(SOLO5_CC) -z solo5-abi=hvt -z solo5-text-start=0x40000000 -Wl,-z,noexecstack $^ -o $@

# Gremlins need the Go thread client at 64 MiB, but no large fixed-address CLI.
GREMLIN_TEXT = 0x08000000
$(OUT)/gremlin-memory.o: memory.c Makefile layout.h ipc.h process.h rootfs.h memfile.h task.h | $(OUT)
	$(SOLO5_CC) -DFIXED_END=$(GREMLIN_TEXT) -I$(SOLO5)/include -O2 -Wall -Wextra -Werror -c $< -o $@

$(OUT)/gremlin-offline.hvt: $(subst $(OUT)/memory.o,$(OUT)/gremlin-memory.o,$(LOADER_OBJS))
	$(SOLO5_CC) -z solo5-abi=hvt -z solo5-text-start=$(GREMLIN_TEXT) -Wl,-z,noexecstack $^ -o $@

$(OUT)/gremlin.hvt: $(subst $(OUT)/memory.o,$(OUT)/gremlin-memory.o,$(NET_OBJS)) $(OUT)/cpu.o
	$(SOLO5_CC) -z solo5-abi=hvt -z solo5-text-start=$(GREMLIN_TEXT) -Wl,-z,noexecstack $^ -o $@

.PHONY: gremlin-kernels
gremlin-kernels: $(OUT)/gremlin.hvt $(OUT)/gremlin-offline.hvt

AGENT_PROFILES = sh codex claude grok muse opencode pi prime
AGENT_DISKS = $(addprefix $(OUT)/,$(addsuffix .tar,$(AGENT_PROFILES)))
AGENT_BUILDER = ../../scripts/build-x86-agent.py
AGENT_SYSROOT ?= /

.PHONY: agent-images
agent-images: gremlin-kernels $(OUT)/agent.hvt $(OUT)/agent-offline.hvt $(AGENT_DISKS)

$(AGENT_DISKS): $(OUT)/%.tar: $(AGENT_BUILDER) ../../scripts/pack-x86-agent.py | $(OUT)
	python3 $(AGENT_BUILDER) $* --sysroot "$(AGENT_SYSROOT)" --output "$@"

$(OUT)/prime.tar: ../../scripts/prime-requirements.txt
