/* Copyright (c) 2026 C. Klukas. All rights reserved.
 * SPDX-License-Identifier: MIT
 */
#ifndef CKBSER_H
#define CKBSER_H

typedef struct CkbSerial CkbSerial;

/* OPEN COM options that shape the text a channel sends and reads. */
enum { CKB_SERIAL_ASC = 1, CKB_SERIAL_BIN = 2, CKB_SERIAL_LF = 4 };

extern unsigned ckb_serial_open_count;

const char *ckb_serial_open(const char *name, CkbSerial **channel);
const char *ckb_serial_close(CkbSerial *channel);
void ckb_serial_poll(void);
unsigned ckb_serial_count(CkbSerial *channel);
unsigned ckb_serial_transmit_capacity(const CkbSerial *channel);
unsigned ckb_serial_mode(const CkbSerial *channel);
int ckb_serial_eof(CkbSerial *channel);
const char *ckb_serial_read(CkbSerial *channel, char *bytes, unsigned length);
const char *ckb_serial_write(CkbSerial *channel, const char *bytes, unsigned length);

#endif
