// SPDX-License-Identifier: BSD-2-Clause-Patent
// STMicroelectronics FingerTipS (ST FTS / FTM5) SPI touch protocol core for
// Xiaomi 12X (psyche, SM8250-AC). Freestanding C: no libc/kernel headers.
#include "StFtsProtocol.h"

static void stfts_zero(void *dst, size_t n) {
    uint8_t *p = (uint8_t *)dst;
    for (size_t i = 0; i < n; ++i) p[i] = 0;
}

int stfts_probe(struct StFtsState *st) {
    if (!st || !st->io.transfer) return -22;
    // FTM5 SPI hardware register read: 0xA6 + 4-byte address (0x20000000) + 1 dummy + 4 data
    stfts_zero(st->tx, 10);
    stfts_zero(st->rx, 10);
    st->tx[0] = STFTS_CMD_REG_READ;
    st->tx[1] = 0x20u;
    st->tx[2] = 0x00u;
    st->tx[3] = 0x00u;
    st->tx[4] = 0x00u;
    st->tx[5] = 0x00u; // dummy byte
    int rc = st->io.transfer(st->io.context, st->tx, st->rx, 10);
    if (rc != 0) return rc;

    st->chip_id[0] = st->rx[6];
    st->chip_id[1] = st->rx[7];
    // ST FTM5 family reports 0x36/0x39/0x50/0x52 etc.; reject bus-floating 0x00/0xFF.
    if ((st->chip_id[0] == 0x00u && st->chip_id[1] == 0x00u) ||
        (st->chip_id[0] == 0xFFu && st->chip_id[1] == 0xFFu)) {
        return -19; // -ENODEV
    }
    return 0;
}

int stfts_enable_scan(struct StFtsState *st) {
    if (!st || !st->io.transfer) return -22;
    // Scan mode active: 0xA0 0x00 0x01 (full active multi-touch scan).
    st->tx[0] = STFTS_CMD_SCAN_MODE;
    st->tx[1] = 0x00u;
    st->tx[2] = 0x01u;
    return st->io.transfer(st->io.context, st->tx, st->rx, 3);
}

static int stfts_read_one_event(struct StFtsState *st, uint8_t evt[STFTS_EVENT_SIZE]) {
    stfts_zero(st->tx, 2 + STFTS_EVENT_SIZE);
    stfts_zero(st->rx, 2 + STFTS_EVENT_SIZE);
    st->tx[0] = STFTS_CMD_FIFO_READ;
    st->tx[1] = 0x00u; // dummy byte
    int rc = st->io.transfer(st->io.context, st->tx, st->rx, 2 + STFTS_EVENT_SIZE);
    if (rc != 0) return rc;
    for (unsigned i = 0; i < STFTS_EVENT_SIZE; ++i) {
        evt[i] = st->rx[2 + i];
    }
    return 0;
}

int stfts_poll_frame(struct StFtsState *st, unsigned *count,
                     struct Fts5652Contact *contacts, unsigned capacity) {
    if (!st || !count || !contacts) return -22;

    uint8_t evt[STFTS_EVENT_SIZE];
    for (unsigned n = 0; n < STFTS_MAX_EVENTS; ++n) {
        int rc = stfts_read_one_event(st, evt);
        if (rc != 0) return rc;

        uint8_t eid = evt[0];
        if (eid == STFTS_EVT_EMPTY || eid == 0xFFu) {
            break;
        }
        if (eid == STFTS_EVT_ENTER_PTR || eid == STFTS_EVT_MOTION_PTR || eid == STFTS_EVT_LEAVE_PTR) {
            // FTM5 pointer event layout:
            //   byte 1: [7:4] touch_id (0..9), [3:0] touch_type
            //   byte 2: x[7:0]
            //   byte 3: [3:0] x[11:8], [7:4] y[3:0]
            //   byte 4: y[11:4]
            //   byte 5: pressure / z
            //   byte 6: major/minor area
            // Note: in super-resolution firmware (st_fts_l3a.ftb), coordinates may
            // be 12-bit scaled to 1080x2400 or 14-bit (0..10800 x 0..24000).
            unsigned tid = (evt[1] >> 4) & 0x0Fu;
            if (tid < STFTS_MAX_CONTACTS) {
                if (eid == STFTS_EVT_LEAVE_PTR) {
                    st->active_mask &= (uint8_t)~(1u << tid);
                    st->slots[tid].event = 1;
                } else {
                    int x = (int)evt[2] | ((int)(evt[3] & 0x0Fu) << 8);
                    int y = ((int)(evt[3] >> 4) & 0x0Fu) | ((int)evt[4] << 4);
                    // Scale 12-bit panel coordinates into STFTS_AXIS space if needed.
                    if (x <= 1080 && y <= 2400) {
                        x *= 10;
                        y *= 10;
                    }
                    if (x > STFTS_AXIS_X) x = STFTS_AXIS_X;
                    if (y > STFTS_AXIS_Y) y = STFTS_AXIS_Y;
                    st->slots[tid].id = (int)tid;
                    st->slots[tid].x = x;
                    st->slots[tid].y = y;
                    st->slots[tid].event = (eid == STFTS_EVT_ENTER_PTR) ? 0 : 2;
                    st->slots[tid].pressure = evt[5] ? (int)evt[5] : 64;
                    st->slots[tid].area = evt[6] & 0x0Fu;
                    st->active_mask |= (uint8_t)(1u << tid);
                }
            }
        }
        // byte 7 bit 0..4 holds remaining events in FIFO on FTM5.
        if ((evt[7] & 0x1Fu) == 0u) {
            break;
        }
    }

    unsigned out = 0;
    for (unsigned i = 0; i < STFTS_MAX_CONTACTS && out < capacity; ++i) {
        if (st->active_mask & (1u << i)) {
            contacts[out++] = st->slots[i];
        }
    }
    *count = out;
    return 0;
}
