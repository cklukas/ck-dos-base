/* Copyright (c) 2026 C. Klukas. All rights reserved.
 * SPDX-License-Identifier: MIT
 */

#include "CKBSER.H"

#include <ctype.h>
#include <malloc.h>
#include <stdlib.h>
#include <string.h>
#if defined(__WATCOMC__) || defined(_MSDOS)
#include <conio.h>
#ifdef __WATCOMC__
#include <i86.h>
#else
#include <dos.h>
#endif
#endif

#if defined(__WATCOMC__) || defined(_MSDOS)

enum { DATA, INTERRUPTS, FIFO_CONTROL, LINE_CONTROL, MODEM_CONTROL, LINE_STATUS, MODEM_STATUS };
enum { DATA_READY = 0x01, OVERRUN = 0x02, RX_ERROR = 0x1c, TX_READY = 0x20, TX_EMPTY = 0x40 };
enum { DTR = 0x01, RTS = 0x02, CTS = 0x10, DSR = 0x20, DCD = 0x80 };
enum { SERIAL_PORTS = 2, FIFO_BYTES = 16, BUFFER_BYTES = 512, TX_TIMEOUT_TICKS = 18 };

typedef struct {
    unsigned baud, line, modem, receive_size, transmit_size, mode;
    unsigned signal_ms[3];
} SerialSettings;

struct CkbSerial {
    unsigned base, head, count, status;
    unsigned signal_ms[3];
    unsigned capacity, transmit_size, mode;
    int end_of_file;
    unsigned char __far *buffer;
};

static CkbSerial *ports[SERIAL_PORTS];
unsigned ckb_serial_open_count;
static const unsigned signal_mask[] = {CTS, DSR, DCD};

/* The number in text..end with blanks ignored, or -1 for any other
 * character or a value above limit. An empty field reads as 0. */
static long field_number(const char *text, const char *end, long limit)
{
    long n = 0;
    for (; text < end; ++text) {
        if (*text == ' ') continue;
        if (*text < '0' || *text > '9' || (n = n * 10 + (*text - '0')) > limit) return -1;
    }
    return n;
}

static int blank(const char *text, const char *end)
{
    while (text < end && *text == ' ') ++text;
    return text == end;
}

/* QBasic 1.0's COMn: option string: speed, parity, data bits and stop bits
 * by position, then keywords in any order. Blanks are ignored throughout,
 * though a parity field of blanks alone is an error. A keyword's number
 * runs 0-65535 and defaults to 0; ASC or BIN may appear once. */
static int settings(const char *text, SerialSettings *out)
{
    static const unsigned baud_rates[] = {75, 110, 150, 300, 600, 1200, 1800, 2400, 4800, 9600, 19200};
    static const char parity[] = "NOEMS";
    static const unsigned parity_bits[] = {0, 8, 24, 40, 56};
    static const char keywords[][4] = {"CS", "DS", "CD", "RB", "TB", "OP", "RS", "LF", "PE", "ASC", "BIN"};
    enum { CS, DS, CD, RB, TB, OP, RS, LF, PE, ASC, BIN, KEYWORDS };
    long baud = 300, data = 7, stop = 1, value;
    unsigned line_parity = 24, field, i;
    int explicit_cts = 0;
    memset(out, 0, sizeof(*out));
    out->modem = DTR | RTS;
    out->receive_size = out->transmit_size = BUFFER_BYTES;
    out->signal_ms[0] = out->signal_ms[1] = 1000;
    for (field = 0;; ++field) {
        const char *end = strchr(text, ',');
        if (!end) end = text + strlen(text);
        if (field == 1 && end > text) {
            const char *mode;
            int letter = 0;
            for (i = 0; text < end; ++text)
                if (*text != ' ' && i++ == 0) letter = toupper((unsigned char)*text);
            if (i != 1 || !(mode = strchr(parity, letter))) return 0;
            line_parity = parity_bits[mode - parity];
        } else if (field < 4 && field != 1 && !blank(text, end)) {
            value = field_number(text, end, 19200);
            if (value < 0) return 0;
            if (field == 0) baud = value;
            else if (field == 2) data = value;
            else stop = value;
        } else if (field >= 4 && !blank(text, end)) {
            char name[4];
            unsigned length = 0;
            for (; text < end && (*text == ' ' || isalpha((unsigned char)*text)); ++text)
                if (*text != ' ') {
                    if (length == 3) return 0;
                    name[length++] = (char)toupper((unsigned char)*text);
                }
            name[length] = 0;
            for (i = 0; i < KEYWORDS && strcmp(name, keywords[i]) != 0; ++i) {}
            value = field_number(text, end, 65535L);
            if (i == KEYWORDS || value < 0 || (i >= RS && !blank(text, end))) return 0;
            if (i <= CD) {
                out->signal_ms[i] = (unsigned)value;
                if (i == CS) explicit_cts = 1;
            } else if (i == RB) out->receive_size = value ? (unsigned)value : BUFFER_BYTES;
            else if (i == TB) out->transmit_size = value ? (unsigned)value : BUFFER_BYTES;
            else if (i == RS) out->modem &= ~RTS;
            else if (i == LF) out->mode |= CKB_SERIAL_LF;
            else if (i >= ASC) {
                if (out->mode & (CKB_SERIAL_ASC | CKB_SERIAL_BIN)) return 0;
                out->mode |= i == ASC ? CKB_SERIAL_ASC : CKB_SERIAL_BIN;
            }
        }
        if (!*end) break;
        text = end + 1;
    }
    for (i = 0; i < sizeof(baud_rates) / sizeof(baud_rates[0]); ++i)
        if (baud_rates[i] == baud) break;
    if (i == sizeof(baud_rates) / sizeof(baud_rates[0]) || data < 5 || data > 8 ||
        stop < 1 || stop > 2 || (data == 8 && line_parity))
        return 0;
    if (!(out->modem & RTS) && !explicit_cts) out->signal_ms[0] = 0;
    out->baud = (unsigned)baud;
    out->line = (unsigned)(data - 5) | (stop == 2 ? 4 : 0) | line_parity;
    return 1;
}

static unsigned receive(CkbSerial *channel)
{
    unsigned i, status = 0;
    for (i = 0; i < FIFO_BYTES; ++i) {
        unsigned byte;
        status = inp(channel->base + LINE_STATUS);
        channel->status |= status & (OVERRUN | RX_ERROR);
        if (!(status & DATA_READY)) break;
        byte = inp(channel->base + DATA);
        if (channel->count == channel->capacity) channel->status |= OVERRUN;
        else {
            unsigned room = channel->capacity - channel->head;
            channel->buffer[channel->count < room ? channel->head + channel->count
                                                  : channel->count - room] = (unsigned char)byte;
            ++channel->count;
        }
    }
    return status;
}

static unsigned long clock_ticks(void)
{
    union REGS regs;
    regs.h.ah = 0;
    int86(0x1a, &regs, &regs);
    return ((unsigned long)regs.x.cx << 16) | regs.x.dx;
}

static unsigned long elapsed_ticks(unsigned long start)
{
    unsigned long now = clock_ticks();
    return now >= start ? now - start : (0x1800B0UL - start) + now;
}

static const char *wait_transmitter(CkbSerial *channel, unsigned line_bit, int check_modem)
{
    unsigned long start = clock_ticks();
    for (;;) {
        unsigned modem = check_modem ? inp(channel->base + MODEM_STATUS) : 0;
        unsigned i, waiting = 0;
        unsigned long elapsed;
        unsigned line_status = receive(channel);
        if (check_modem) for (i = 0; i < 3; ++i) {
            if (channel->signal_ms[i] && !(modem & signal_mask[i])) waiting |= 1 << i;
        }
        if (!waiting && (line_status & line_bit)) return NULL;
        elapsed = elapsed_ticks(start);
        for (i = 0; i < 3; ++i)
            if ((waiting & (1 << i)) && elapsed > (channel->signal_ms[i] * 182UL) / 10000)
                return "Device timeout";
        if (!waiting && elapsed >= TX_TIMEOUT_TICKS) return "Device timeout";
    }
}

const char *ckb_serial_open(const char *name, CkbSerial **channel)
{
    SerialSettings config;
    CkbSerial *port;
    unsigned index = name[3] - '1';
    unsigned base = *(const unsigned __far *)MK_FP(0x40, index * 2);
    unsigned divisor;
    /* QBasic rejects a bad option string before it looks for the port. */
    if (!settings(name + 5, &config)) return "Bad file name";
    if (!base) return "Device unavailable";
    if (ports[index]) return "File already open";
    port = calloc(1, sizeof(*port));
    if (port) port->buffer = _fmalloc(config.receive_size);
    if (!port || !port->buffer) {
        free(port);
        return "Out of memory";
    }
    port->base = base;
    port->capacity = config.receive_size;
    port->transmit_size = config.transmit_size;
    port->mode = config.mode;
    memcpy(port->signal_ms, config.signal_ms, sizeof(port->signal_ms));
    divisor = (unsigned)((115200UL + config.baud / 2) / config.baud);
    outp(base + LINE_CONTROL, config.line | 0x80); /* DLAB */
    outp(base + DATA, divisor & 0xff);
    outp(base + INTERRUPTS, divisor >> 8);
    outp(base + LINE_CONTROL, config.line);
    outp(base + INTERRUPTS, 0); /* Receive is serviced by polling. */
    outp(base + FIFO_CONTROL, 0x07); /* Enable and reset both FIFOs if present. */
    outp(base + MODEM_CONTROL, config.modem);
    *channel = ports[index] = port;
    ++ckb_serial_open_count;
    return NULL;
}

const char *ckb_serial_close(CkbSerial *channel)
{
    const char *error = wait_transmitter(channel, TX_EMPTY, 0);
    unsigned i;
    for (i = 0; i < SERIAL_PORTS; ++i)
        if (ports[i] == channel) ports[i] = NULL;
    outp(channel->base + MODEM_CONTROL, 0);
    outp(channel->base + FIFO_CONTROL, 0);
    _ffree(channel->buffer);
    free(channel);
    --ckb_serial_open_count;
    return error;
}

void ckb_serial_poll(void)
{
    unsigned i;
    for (i = 0; i < SERIAL_PORTS; ++i)
        if (ports[i]) receive(ports[i]);
}

unsigned ckb_serial_count(CkbSerial *channel)
{
    receive(channel);
    return channel->count;
}

unsigned ckb_serial_transmit_capacity(const CkbSerial *channel)
{
    return channel->transmit_size;
}

unsigned ckb_serial_mode(const CkbSerial *channel)
{
    return channel->mode;
}

/* ASC ends the input at the CTRL+Z it delivers; otherwise EOF is an empty buffer. */
int ckb_serial_eof(CkbSerial *channel)
{
    return channel->end_of_file || ckb_serial_count(channel) == 0;
}

const char *ckb_serial_read(CkbSerial *channel, char *bytes, unsigned length)
{
    while (length--) {
        do {
            receive(channel);
            if (channel->status) {
                unsigned status = channel->status;
                channel->status = 0;
                return status & OVERRUN ? "Communications buffer overflow" : "Read error";
            }
        } while (!channel->count);
        *bytes = (char)channel->buffer[channel->head];
        if (*bytes++ == 26 && (channel->mode & CKB_SERIAL_ASC)) channel->end_of_file = 1;
        if (++channel->head == channel->capacity) channel->head = 0;
        --channel->count;
    }
    return NULL;
}

const char *ckb_serial_write(CkbSerial *channel, const char *bytes, unsigned length)
{
    while (length--) {
        const char *error = wait_transmitter(channel, TX_READY, 1);
        if (error) return error;
        outp(channel->base + DATA, (unsigned char)*bytes++);
    }
    return NULL;
}

#else

unsigned ckb_serial_open_count;

const char *ckb_serial_open(const char *name, CkbSerial **channel)
{
    (void)name;
    (void)channel;
    return "Device unavailable";
}

const char *ckb_serial_close(CkbSerial *channel)
{
    (void)channel;
    return "Device unavailable";
}

void ckb_serial_poll(void) {}

unsigned ckb_serial_count(CkbSerial *channel)
{
    (void)channel;
    return 0;
}

unsigned ckb_serial_transmit_capacity(const CkbSerial *channel)
{
    (void)channel;
    return 0;
}

unsigned ckb_serial_mode(const CkbSerial *channel)
{
    (void)channel;
    return 0;
}

int ckb_serial_eof(CkbSerial *channel)
{
    (void)channel;
    return 1;
}

const char *ckb_serial_read(CkbSerial *channel, char *bytes, unsigned length)
{
    (void)channel;
    (void)bytes;
    (void)length;
    return "Device unavailable";
}

const char *ckb_serial_write(CkbSerial *channel, const char *bytes, unsigned length)
{
    (void)channel;
    (void)bytes;
    (void)length;
    return "Device unavailable";
}

#endif
