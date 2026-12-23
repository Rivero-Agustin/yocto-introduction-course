// SPDX-License-Identifier: GPL-2.0
#define pr_fmt(fmt) KBUILD_MODNAME ": " fmt

#include <linux/init.h>
#include <linux/kernel.h>
#include <linux/module.h>

static char *name = "world";
module_param(name, charp, 0644);
MODULE_PARM_DESC(name, "Name to greet on module load/unload");

static int __init hello_init(void)
{
pr_info("Hello, %s!\n", name);
return 0;
}

static void __exit hello_exit(void)
{
pr_info("Goodbye, %s!\n", name);
}

module_init(hello_init);
module_exit(hello_exit);

MODULE_LICENSE("GPL");
MODULE_AUTHOR("Agustin Rivero");
MODULE_DESCRIPTION("Simple greeting kernel module with name parameter");
