/*
 * Read the file pages that a normal startup needs, in file order.
 *
 * Programs are paged in 4 KiB at a time, and UBIFS does no read-ahead for that.
 * On this NAND scattered pages cost about 2 ms each, pages in order a quarter.
 *
 *   preload record < paths > list    which pages of these files are cached now (root)
 *   preload run list                 read them
 *
 * An outdated list is harmless: it only loads pages that are not needed.
 */
#define _GNU_SOURCE
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

#define PG 4096L
#define GAP 4		/* join ranges that are at most this many pages apart */

static void record(char *path)
{
	struct stat st;
	int fd = open(path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK);
	long n, i, start = -1, last = -1;
	unsigned char *v;
	void *m;

	if (fd < 0)
		return;
	if (fstat(fd, &st) || !S_ISREG(st.st_mode) || !st.st_size)
		goto out;
	m = mmap(NULL, st.st_size, PROT_READ, MAP_SHARED, fd, 0);
	if (m == MAP_FAILED)
		goto out;
	n = (st.st_size + PG - 1) / PG;
	v = malloc(n);
	if (v && !mincore(m, st.st_size, v)) {
		for (i = 0; i <= n; i++) {
			if (i < n && (v[i] & 1)) {
				if (start < 0) {
					start = i;
					if (last < 0)
						printf("F %s\n", path);
				}
				last = i;
			} else if (start >= 0 && (i == n || i - last > GAP)) {
				printf("R %ld %ld\n", start, last - start + 1);
				start = -1;
			}
		}
	}
	free(v);
	munmap(m, st.st_size);
out:
	close(fd);
}

static int run(const char *list)
{
	static char buf[128 * 1024], line[4200];
	FILE *f = fopen(list, "re");
	int fd = -1;

	if (!f) {
		perror(list);
		return 1;
	}
	while (fgets(line, sizeof(line), f)) {
		long s, n;

		line[strcspn(line, "\n")] = 0;
		if (line[0] == 'F' && line[1] == ' ') {
			if (fd >= 0)
				close(fd);
			fd = open(line + 2, O_RDONLY | O_CLOEXEC);
		} else if (fd >= 0 && sscanf(line, "R %ld %ld", &s, &n) == 2) {
			off_t o = (off_t)s * PG, e = o + (off_t)n * PG;

			while (o < e) {
				size_t want = e - o < (off_t)sizeof(buf) ? e - o : sizeof(buf);
				ssize_t r = pread(fd, buf, want, o);

				if (r <= 0)
					break;
				o += r;
			}
		}
	}
	fclose(f);
	return 0;
}

int main(int argc, char **argv)
{
	char path[4096];

	if (argc == 3 && !strcmp(argv[1], "run"))
		return run(argv[2]);
	if (argc != 2 || strcmp(argv[1], "record")) {
		fprintf(stderr, "usage: preload record < paths > list | preload run list\n");
		return 2;
	}
	while (fgets(path, sizeof(path), stdin)) {
		path[strcspn(path, "\n")] = 0;
		record(path);
	}
	return 0;
}
