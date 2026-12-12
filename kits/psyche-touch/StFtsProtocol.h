// SPDX-License-Identifier: BSD-2-Clause-Patent
// STMicroelectronics FingerTipS (ST FTS / FTM5) SPI touch protocol for
// Xiaomi 12X (psyche, SM8250-AC, st_fts_l3a.ftb on qupv3_se4_spi @ 8 MHz).
//
// Wire format follows the Linux/Xiaomi fts_spi driver (st,spi):
//   - Register/SysInfo read: 0xA6 <addr_hi> <addr_lo> <dummy> -> payload
//   - FIFO event read (single): 0x86 <dummy> -> 8-byte event packet
//   - FIFO event read (all):    0x87 <dummy> -> N * 8-byte packets
//   - Event IDs:
//       0x03 = Controller Ready
//       0x13 = Enter Pointer (finger down)
//       0x23 = Motion Pointer (finger move)
//       0x33 = Leave Pointer (finger up)
//   - Coordinates in super-resolution mode (fts,support-super-resolution = <1>):
//       X in 0..10800 (0.1 px of 1080), Y in 0..24000 (0.1 px of 2400).
#ifndef ST_FTS_PROTOCOL_H
#define ST_FTS_PROTOCOL_H

#include <stddef.h>
#include <stdint.h>
#include "FocalTouchProtocol.h"

#ifdef __cplusplus
extern "C" {
#endif

#define STFTS_MAX_CONTACTS     10
#define STFTS_EVENT_SIZE       8
#define STFTS_MAX_EVENTS       32

// Panel coordinate range from psyche-sm8250.dtsi (fts,x-max / fts,y-max).
#define STFTS_AXIS_X           10800
#define STFTS_AXIS_Y           24000

// SPI command opcodes (FTM5 4-wire SPI protocol from Xiaomi 12X fts_spi/ftsHardware.h).
#define STFTS_CMD_REG_READ     0xFBu   // FTS_CMD_HW_REG_R (SPI)
#define STFTS_CMD_REG_WRITE    0xFAu   // FTS_CMD_HW_REG_W (SPI)
#define STFTS_CMD_FIFO_READ    0x87u   // FIFO_CMD_READALL / READONE (SPI)
#define STFTS_CMD_FIFO_READALL 0x87u
#define STFTS_CMD_SCAN_MODE    0xA0u   // FTS_CMD_SCAN_MODE

// Event packet IDs (top nibble of byte 0; bits 3:2 carry major[5:4]).
#define STFTS_EVT_EMPTY        0x00u
#define STFTS_EVT_CTRL_READY   0x03u
#define STFTS_EVT_ENTER_NIB    0x10u
#define STFTS_EVT_MOTION_NIB   0x20u
#define STFTS_EVT_LEAVE_NIB    0x30u

struct StFtsState {
    struct Fts5652IO io;
    uint8_t chip_id[2];
    uint8_t active_mask;
    struct Fts5652Contact slots[STFTS_MAX_CONTACTS];
    uint8_t tx[2 + STFTS_EVENT_SIZE * 8];
    uint8_t rx[2 + STFTS_EVENT_SIZE * 8];
};

// Probe chip ID via 0xA6 system register read (0x20000000 -> chip ID bytes).
// Returns 0 if a valid non-zero/non-0xFF ST FTS chip ID answers, else negative errno.
int stfts_probe(struct StFtsState *st);

// Enable active touch scan mode (command 0xA0 0x00 0x01).
int stfts_enable_scan(struct StFtsState *st);

// Drain pending 8-byte events from the FIFO and return current active contacts
// in Fts5652Contact format (x in 0..STFTS_AXIS_X, y in 0..STFTS_AXIS_Y).
int stfts_poll_frame(struct StFtsState *st, unsigned *count,
                     struct Fts5652Contact *contacts, unsigned capacity);

#ifdef __cplusplus
}
#endif

#endif
