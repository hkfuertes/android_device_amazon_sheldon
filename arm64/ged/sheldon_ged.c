// SPDX-License-Identifier: GPL-2.0
/* MediaTek GED gralloc-extra metadata ABI only. GPU power stays with MFG.
 * See drivers/gpu/mediatek/ged/include/ged_bridge_id.h on MT8188.
 */
#include <linux/anon_inodes.h>
#include <linux/compat.h>
#include <linux/file.h>
#include <linux/module.h>
#include <linux/proc_fs.h>
#include <linux/ratelimit.h>
#include <linux/slab.h>
#include <linux/uaccess.h>

#define GE_ALLOC 100
#define GE_GET 101
#define GE_SET 102
#define GE_INFO 105
#define MAX_REGIONS 32
#define MAX_BYTES 8192

struct ge_package {
	u32 function, size;
	void __user *in;
	u32 in_size;
	void __user *out;
	u32 out_size;
};
struct ge_package32 {
	u32 function, size, in, in_size, out, out_size;
};
struct ge_buffer {
	u64 id;
	struct mutex lock;
	u32 count;
	struct {
		u32 bytes;
		u32 *data;
	} region[];
};
static atomic64_t next_id = ATOMIC64_INIT(0);

static int ge_release(struct inode *inode, struct file *file)
{
	struct ge_buffer *b = file->private_data;
	u32 i;

	for (i = 0; i < b->count; i++)
		kfree(b->region[i].data);
	kfree(b);
	return 0;
}

static const struct file_operations ge_entry = {
	.owner = THIS_MODULE,
	.release = ge_release,
};

static int ge_alloc(struct ge_package *p)
{
	u32 sizes[1 + MAX_REGIONS], i, count;
	struct ge_buffer *b;
	struct file *file;
	struct { int fd, error; } result = {0};

	if (p->in_size < 8 || p->in_size > sizeof(sizes) || p->out_size != sizeof(result))
		return -EINVAL;
	if (copy_from_user(sizes, p->in, p->in_size))
		return -EFAULT;
	count = sizes[0];
	if (!count || count > MAX_REGIONS || p->in_size != (1 + count) * sizeof(u32))
		return -EINVAL;
	for (i = 1; i <= count; i++)
		if (sizes[i] > MAX_BYTES)
			return -EINVAL;
	b = kzalloc(sizeof(*b) + count * sizeof(b->region[0]), GFP_KERNEL);
	if (!b)
		return -ENOMEM;
	mutex_init(&b->lock);
	b->id = atomic64_inc_return(&next_id);
	b->count = count;
	for (i = 0; i < count; i++)
		b->region[i].bytes = sizes[i + 1];
	file = anon_inode_getfile("gralloc_extra", &ge_entry, b, O_RDWR);
	if (IS_ERR(file)) {
		kfree(b);
		return PTR_ERR(file);
	}
	result.fd = get_unused_fd_flags(O_CLOEXEC);
	if (result.fd < 0) {
		fput(file);
		return result.fd;
	}
	if (copy_to_user(p->out, &result, sizeof(result))) {
		put_unused_fd(result.fd);
		fput(file);
		return -EFAULT;
	}
	fd_install(result.fd, file);
	return 0;
}

static int ge_access(struct ge_package *p, unsigned int op)
{
	struct { u32 fd, region, offset, words; } q = {0};
	struct { u64 id; u32 error, padding; } info = {0};
	struct fd fd;
	struct ge_buffer *b;
	u32 header = op == GE_INFO ? sizeof(q.fd) : sizeof(q);
	u32 limit, bytes, *data;
	int err = -EINVAL;

	if (p->in_size < header || p->out_size < sizeof(u32))
		return -EINVAL;
	if (copy_from_user(&q, p->in, header))
		return -EFAULT;
	fd = fdget(q.fd);
	if (!fd.file)
		return -EBADF;
	if (fd.file->f_op != &ge_entry)
		goto done;
	b = fd.file->private_data;
	if (op == GE_INFO) {
		if (p->out_size != sizeof(info))
			goto done;
		info.id = b->id;
		err = copy_to_user(p->out, &info, sizeof(info)) ? -EFAULT : 0;
		goto done;
	}
	if (q.region >= b->count)
		goto done;
	limit = b->region[q.region].bytes / sizeof(u32);
	if (!q.words || q.offset > limit || q.words > limit - q.offset)
		goto done;
	bytes = q.words * sizeof(u32);
	if (op == GE_SET ? p->in_size - header < bytes : p->out_size - sizeof(u32) < bytes)
		goto done;
	data = kzalloc(bytes, GFP_KERNEL);
	if (!data) {
		err = -ENOMEM;
		goto done;
	}
	if (op == GE_SET && copy_from_user(data, p->in + header, bytes)) {
		err = -EFAULT;
		goto free_data;
	}
	mutex_lock(&b->lock);
	err = 0;
	if (op == GE_SET) {
		if (!b->region[q.region].data)
			b->region[q.region].data = kzalloc(b->region[q.region].bytes, GFP_KERNEL);
		if (b->region[q.region].data)
			memcpy(b->region[q.region].data + q.offset, data, bytes);
		else
			err = -ENOMEM;
	} else if (b->region[q.region].data) {
		memcpy(data, b->region[q.region].data + q.offset, bytes);
	}
	mutex_unlock(&b->lock);
	if (!err && op == GE_GET && copy_to_user(p->out + sizeof(u32), data, bytes))
		err = -EFAULT;
	if (!err && put_user(0, (u32 __user *)p->out))
		err = -EFAULT;
free_data:
	kfree(data);
done:
	fdput(fd);
	return err;
}

static long ge_ioctl(struct file *file, unsigned int cmd, unsigned long arg)
{
	struct ge_package p;
	unsigned int op = _IOC_NR(cmd);
	int ret;

	if (_IOC_TYPE(cmd) != 'g' || (op != GE_ALLOC && op != GE_GET && op != GE_SET && op != GE_INFO))
		return -ENOTTY;
	if (is_compat_task()) {
		struct ge_package32 c;

		if (copy_from_user(&c, compat_ptr(arg), sizeof(c)))
			return -EFAULT;
		p.in = compat_ptr(c.in);
		p.out = compat_ptr(c.out);
		p.in_size = c.in_size;
		p.out_size = c.out_size;
	} else if (copy_from_user(&p, (void __user *)arg, sizeof(p))) {
		return -EFAULT;
	}
	ret = op == GE_ALLOC ? ge_alloc(&p) : ge_access(&p, op);
	if (ret)
		pr_debug_ratelimited("sheldon-ged: op=%u in=%u out=%u error=%d\n", op, p.in_size, p.out_size, ret);
	return ret;
}

static const struct file_operations ge_bridge = {
	.owner = THIS_MODULE,
	.unlocked_ioctl = ge_ioctl,
	.compat_ioctl = ge_ioctl,
};

static int __init ge_init(void)
{
	return proc_create("ged", 0666, NULL, &ge_bridge) ? 0 : -ENOMEM;
}
static void __exit ge_exit(void)
{
	remove_proc_entry("ged", NULL);
}
module_init(ge_init);
module_exit(ge_exit);
MODULE_LICENSE("GPL");
