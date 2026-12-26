/* Clean-room 16-bit MS-DOS CRT stdio, environment, and process stubs (WP-5) */

extern int open(const char *path, int oflag);
extern int creat(const char *path, int mode);
extern int close(int fd);
extern int read(int fd, void *buf, unsigned int count);
extern int write(int fd, const void *buf, unsigned int count);
extern long lseek(int fd, long offset, int origin);
extern unsigned int strlen(const char *s);
extern int _dos_exec(const char *prog, const char *tail);
extern void *malloc(unsigned int size);
extern void free(void *ptr);
extern void *memcpy(void *dst, const void *src, unsigned int count);

#define READ_AHEAD 2048

struct _iobuf {
    char *_ptr;
    int _cnt;
    char *_base;
    char _flag;
    char _file;
};

struct _iobuf _iob[20] = {
    { (char *)0, 0, (char *)0, 0x01, 0 },
    { (char *)0, 0, (char *)0, 0x02, 1 },
    { (char *)0, 0, (char *)0, 0x02, 2 },
    { (char *)0, 0, (char *)0, 0x03, 3 },
    { (char *)0, 0, (char *)0, 0x02, 4 }
};

/* getc and putc count _cnt down before they come here.  Input is buffered:
 * _cnt characters at _ptr are read ahead, or none when there is no memory for
 * the buffer.  Output is not, so there it goes back to 0: left alone, it wraps
 * after 32768 characters. */
int _filbuf(struct _iobuf *f) {
    unsigned char one;
    int n;
    if (f->_base == (char *)0) {
        f->_base = (char *)malloc(READ_AHEAD);
    }
    n = f->_base == (char *)0 ? read((int)f->_file, &one, 1)
                              : read((int)f->_file, f->_base, READ_AHEAD);
    if (n <= 0) {
        f->_cnt = 0;
        f->_flag |= n < 0 ? 0x20 : 0x10;
        return -1;
    }
    f->_cnt = n - 1;
    if (f->_base == (char *)0) {
        return (int)one;
    }
    f->_ptr = f->_base;
    return (int)(unsigned char)*f->_ptr++;
}

/* Move the file position back over the characters that were read ahead. */
static void drop_input(struct _iobuf *f) {
    if (f->_cnt > 0) {
        lseek((int)f->_file, -(long)f->_cnt, 1);
    }
    f->_cnt = 0;
}

int _flsbuf(int c, struct _iobuf *f) {
    unsigned char ch = (unsigned char)c;
    f->_cnt = 0;
    if (write((int)f->_file, &ch, 1) != 1) {
        f->_flag |= 0x20;
        return -1;
    }
    return (int)ch;
}

struct _iobuf *fopen(const char *path, const char *mode) {
    int i;
    int fd;
    if (mode[0] == 'w') {
        fd = creat(path, 0);
    } else if (mode[0] == 'r' && mode[1] == '+') {
        fd = open(path, 2);
    } else if (mode[0] == 'a') {
        fd = open(path, 2);
        if (fd < 0) {
            fd = creat(path, 0);
        } else {
            lseek(fd, 0L, 2);
        }
    } else {
        fd = open(path, 0);
    }
    if (fd < 0) {
        return (struct _iobuf *)0;
    }
    for (i = 5; i < 20; ++i) {
        if (_iob[i]._flag == 0) {
            _iob[i]._ptr = (char *)0;
            _iob[i]._cnt = 0;
            _iob[i]._base = (char *)0;
            _iob[i]._flag = (mode[0] == 'w' || mode[0] == 'a') ? 0x02 : 0x01;
            _iob[i]._file = (char)fd;
            return &_iob[i];
        }
    }
    close(fd);
    return (struct _iobuf *)0;
}

int fflush(struct _iobuf *f) {
    (void)f;
    return 0;
}

unsigned int fread(void *buf, unsigned int size, unsigned int count, struct _iobuf *f) {
    unsigned int total = size * count;
    unsigned int got = 0;
    char *p = (char *)buf;
    int n;
    if (total == 0 || size == 0 || f == (struct _iobuf *)0) {
        return 0;
    }
    if (f->_cnt > 0) {
        got = (unsigned int)f->_cnt < total ? (unsigned int)f->_cnt : total;
        memcpy(p, f->_ptr, got);
        f->_ptr += got;
        f->_cnt -= got;
    }
    while (got < total) {
        n = read((int)f->_file, p + got, total - got);
        if (n <= 0) {
            break;
        }
        got += (unsigned int)n;
    }
    return got / size;
}

int fseek(struct _iobuf *f, long offset, int origin) {
    if (f == (struct _iobuf *)0) {
        return -1;
    }
    drop_input(f);
    return (lseek((int)f->_file, offset, origin) < 0L) ? -1 : 0;
}

long ftell(struct _iobuf *f) {
    if (f == (struct _iobuf *)0) {
        return -1L;
    }
    drop_input(f);
    return lseek((int)f->_file, 0L, 1);
}

int fgetc(struct _iobuf *f) {
    if (f == (struct _iobuf *)0) {
        return -1;
    }
    return --f->_cnt >= 0 ? (int)(unsigned char)*f->_ptr++ : _filbuf(f);
}

int fputc(int c, struct _iobuf *f) {
    unsigned char ch = (unsigned char)c;
    if (f == (struct _iobuf *)0) {
        return -1;
    }
    drop_input(f);
    if (write((int)f->_file, &ch, 1) != 1) {
        return -1;
    }
    return (int)ch;
}

int fclose(struct _iobuf *f) {
    int rc;
    if (f == (struct _iobuf *)0) {
        return -1;
    }
    free(f->_base);
    f->_base = (char *)0;
    rc = close((int)f->_file);
    f->_flag = 0;
    return rc;
}

unsigned int fwrite(const void *buf, unsigned int size, unsigned int count, struct _iobuf *f) {
    unsigned int total = size * count;
    int written;
    if (total == 0) {
        return 0;
    }
    drop_input(f);
    written = write((int)f->_file, buf, total);
    if (written <= 0) {
        return 0;
    }
    return (unsigned int)written / size;
}

int fputs(const char *s, struct _iobuf *f) {
    unsigned int len = strlen(s);
    if (len == 0) {
        return 0;
    }
    drop_input(f);
    return (write((int)f->_file, s, len) == (int)len) ? 0 : -1;
}

static void fmt_uint(char **dst, unsigned long v, unsigned int base, int upper, int width, char pad) {
    char tmp[16];
    int i = 0;
    const char *digits = upper ? "0123456789ABCDEF" : "0123456789abcdef";
    if (v == 0) {
        tmp[i++] = '0';
    } else {
        while (v != 0) {
            tmp[i++] = digits[v % base];
            v /= base;
        }
    }
    while (i < width && i < 16) {
        tmp[i++] = pad;
    }
    while (i > 0) {
        *(*dst)++ = tmp[--i];
    }
}

static int vsprintf_mini(char *out, const char *fmt, char *ap) {
    char *start = out;
    while (*fmt != '\0') {
        if (*fmt != '%') {
            *out++ = *fmt++;
            continue;
        }
        ++fmt;
        if (*fmt == '%') {
            *out++ = *fmt++;
            continue;
        }
        {
            int is_long = 0;
            int width = 0;
            char pad = ' ';
            while (*fmt == '-' || *fmt == '+' || *fmt == '0') {
                if (*fmt == '0') pad = '0';
                ++fmt;
            }
            while (*fmt >= '0' && *fmt <= '9') {
                width = width * 10 + (*fmt - '0');
                ++fmt;
            }
            if (*fmt == 'l') {
                is_long = 1;
                ++fmt;
            }
            if (*fmt == 's') {
                char *s = *(char **)ap;
                ap += sizeof(char *);
                if (s == (char *)0) {
                    s = "(null)";
                }
                while (*s != '\0') {
                    *out++ = *s++;
                }
            } else if (*fmt == 'c') {
                int c = *(int *)ap;
                ap += sizeof(int);
                *out++ = (char)c;
            } else if (*fmt == 'd' || *fmt == 'i') {
                long v = is_long ? *(long *)ap : (long)(*(int *)ap);
                ap += is_long ? sizeof(long) : sizeof(int);
                if (v < 0) {
                    *out++ = '-';
                    v = -v;
                    if (width > 0) --width;
                }
                fmt_uint(&out, (unsigned long)v, 10, 0, width, pad);
            } else if (*fmt == 'u' || *fmt == 'x' || *fmt == 'X') {
                unsigned long v = is_long ? *(unsigned long *)ap : (unsigned long)(*(unsigned int *)ap);
                unsigned int base = (*fmt == 'u') ? 10 : 16;
                int upper = (*fmt == 'X');
                ap += is_long ? sizeof(long) : sizeof(int);
                fmt_uint(&out, v, base, upper, width, pad);
            } else if (*fmt != '\0') {
                *out++ = *fmt;
            }
            if (*fmt != '\0') {
                ++fmt;
            }
        }
    }
    *out = '\0';
    return (int)(out - start);
}

int sprintf(char *dst, const char *fmt, ...) {
    char *ap = (char *)&fmt + sizeof(fmt);
    return vsprintf_mini(dst, fmt, ap);
}

static void write_text(int fd, const char *buf, int n) {
    int i = 0;
    int start = 0;
    while (i < n) {
        if (buf[i] == '\n') {
            if (i > start) {
                write(fd, buf + start, (unsigned int)(i - start));
            }
            write(fd, "\r\n", 2);
            start = i + 1;
        }
        ++i;
    }
    if (i > start) {
        write(fd, buf + start, (unsigned int)(i - start));
    }
}

int fprintf(struct _iobuf *f, const char *fmt, ...) {
    char buf[512];
    char *ap = (char *)&fmt + sizeof(fmt);
    int n = vsprintf_mini(buf, fmt, ap);
    if (n > 0) {
        drop_input(f);
        write_text((int)f->_file, buf, n);
    }
    return n;
}

int printf(const char *fmt, ...) {
    char buf[512];
    char *ap = (char *)&fmt + sizeof(fmt);
    int n = vsprintf_mini(buf, fmt, ap);
    if (n > 0) {
        write_text(1, buf, n);
    }
    return n;
}

/* The texts for the values of errno that open sets */
static char unknown[] = "Unknown error";
char *sys_errlist[] = {
    "No error", unknown, "No such file or directory", unknown, unknown,
    unknown, unknown, unknown, unknown, unknown, unknown, unknown, unknown,
    "Permission denied", unknown, unknown, unknown, unknown, unknown, unknown,
    unknown, unknown, unknown, unknown, "Too many open files"
};
int sys_nerr = sizeof(sys_errlist) / sizeof(sys_errlist[0]);

char *fgets(char *s, int n, struct _iobuf *f) {
    int i = 0;
    int c;
    if (s == (char *)0 || n <= 0) {
        return (char *)0;
    }
    while (i + 1 < n) {
        c = fgetc(f);
        if (c < 0) {
            if (i == 0) {
                return (char *)0;
            }
            break;
        }
        s[i++] = (char)c;
        if (c == '\n') {
            break;
        }
    }
    s[i] = '\0';
    return s;
}

int sscanf(const char *src, const char *fmt, ...) {
    (void)src;
    (void)fmt;
    return 0;
}

char *getenv(const char *name) {
    (void)name;
    return (char *)0;
}

void (*signal(int sig, void (*func)(int)))(int) {
    (void)sig;
    return func;
}

/* Waits for the program (P_WAIT); cmd is its full path. */
int spawnlp(int mode, const char *cmd, const char *arg0, ...) {
    char tail[126];
    const char **arg = &arg0;
    unsigned int n = 0;
    unsigned int len;
    if (mode != 0) {
        return -1;
    }
    while (*++arg != (char *)0) {
        len = strlen(*arg);
        if (n + len + 1 >= sizeof(tail)) {
            return -1;
        }
        if (n != 0) {
            tail[n++] = ' ';
        }
        memcpy(tail + n, *arg, len);
        n += len;
    }
    tail[n] = '\0';
    return _dos_exec(cmd, tail);
}
