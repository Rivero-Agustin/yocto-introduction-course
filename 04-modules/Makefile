obj-m += hello_agustin.o

KDIR ?= $(HOME)/curso-iomico-embedded-linux/kernel-lab/linux

all:
	$(MAKE) -C $(KDIR) M=$(PWD) modules

clean:
	$(MAKE) -C $(KDIR) M=$(PWD) clean
