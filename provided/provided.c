// SPDX-License-Identifier: GPL-2.0
/*
 * provided.c — the module handed out with the Kernel Modules homework.
 *
 * Checkpoints 1 and 2 are about inspecting and loading a module you did NOT
 * build, and the load has to fail. It is therefore built against a different
 * kernel VERSION (rpi-6.1.y) — not merely a different CONFIG_LOCALVERSION.
 *
 * A LOCALVERSION-only difference would NOT fail: bcm2711_defconfig sets
 * CONFIG_MODVERSIONS=y, and the kernel then ignores the release half of
 * vermagic outright, so such a module loads fine. Verified — see README.md in
 * this directory for the full reasoning and the build recipe.
 */
#define pr_fmt(fmt) KBUILD_MODNAME ": " fmt

#include <linux/init.h>
#include <linux/module.h>
#include <linux/kernel.h>

static char *name = "world";
module_param(name, charp, 0644);
MODULE_PARM_DESC(name, "who to greet");

static int __init provided_init(void)
{
	pr_info("hello, %s!\n", name);
	return 0;
}

static void __exit provided_exit(void)
{
	pr_info("goodbye, %s!\n", name);
}

module_init(provided_init);
module_exit(provided_exit);

MODULE_LICENSE("GPL");
MODULE_AUTHOR("Embedded Linux & Yocto Course");
MODULE_DESCRIPTION("Course sample module");
