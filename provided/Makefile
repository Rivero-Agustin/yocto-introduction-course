obj-m += provided.o

KDIR ?= $(HOME)/work/rpi-linux

all:
	$(MAKE) -C $(KDIR) M=$(PWD) modules
clean:
	$(MAKE) -C $(KDIR) M=$(PWD) clean
