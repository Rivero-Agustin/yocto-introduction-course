// SPDX-License-Identifier: GPL-2.0
#define pr_fmt(fmt) KBUILD_MODNAME ": " fmt

#include <linux/init.h>
#include <linux/kernel.h>
#include <linux/module.h>

static int * volatile null_ptr = NULL;

static int __init crash_init(void)
{
pr_info("triggering deliberate NULL pointer dereference\n");
*null_ptr = 0xdead;
return 0;
}

static void __exit crash_exit(void)
{
pr_info("crashme unloaded\n");
}

module_init(crash_init);
module_exit(crash_exit);

MODULE_LICENSE("GPL");
MODULE_AUTHOR("Agustin Rivero");
MODULE_DESCRIPTION("Deliberate kernel fault module for crash analysis");
