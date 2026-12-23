`ifndef UALINK_DL_TYPES_SV
`define UALINK_DL_TYPES_SV

// ----------------------------------------------------------------------------
// Protocol constants of the DL Flit (UALink 200 Rev 1.0, section 6.3).
// They are localparams on purpose: the specification fixes them, so a test
// must not be able to change them.
// ----------------------------------------------------------------------------
localparam int UALINK_DL_FLIT_BYTES   = 640;
localparam int UALINK_DL_SECTORS      = 157;   // payload sectors of 4 bytes
localparam int UALINK_DL_SEGMENTS     = 5;
localparam int UALINK_DL_TL_SECTORS   = 16;    // sectors of one 64-byte TL Flit
localparam int UALINK_DL_HALF_SEGMENT = 16;    // sectors of the first half segment
localparam int UALINK_DL_SEQ_MAX      = 511;   // valid sequence numbers are 1..511

// Byte offsets in the 640-byte flit (Figure 6-4)
localparam int UALINK_DL_HDR_OFFSET   = 624;   // FH0, FH1, FH2
localparam int UALINK_DL_CRC_OFFSET   = 636;   // CRC0..CRC3

// Element [i] is byte i of the flit, byte 0 is sent first.
typedef bit [UALINK_DL_FLIT_BYTES-1:0][7:0] ualink_dl_raw_t;

// Segment header (Table 6-2)
typedef struct packed {
  bit       tl1_present;   // [7]
  bit [1:0] tl1_msg;       // [6:5]  {M1, M0}
  bit       tl0_present;   // [4]
  bit [1:0] tl0_msg;       // [3:2]  {M1, M0}
  bit       reserved;      // [1]
  bit       alt_sector;    // [0]
} ualink_dl_seg_hdr_t;

// Flit header of an Explicit Sequence Number Flit (Table 6-14)
typedef struct packed {
  bit [2:0] op;            // [23:21]
  bit       payload;       // [20]
  bit [2:0] reserved_hi;   // [19:17]
  bit [8:0] seq_no;        // [16:8]
  bit [7:0] reserved_lo;   // [7:0]
} ualink_dl_flit_hdr_t;

localparam bit [2:0] UALINK_DL_OP_ORIGINAL = 3'b000;

// Result of the receive checks for one DL Flit
typedef enum {
  UALINK_DL_RX_GOOD,
  UALINK_DL_RX_NOP,        // NOP Flit, ignored in Release 1
  UALINK_DL_RX_BAD_CRC,
  UALINK_DL_RX_BAD_HDR,    // op or reserved bits not legal in Release 1
  UALINK_DL_RX_BAD_SEQ,
  UALINK_DL_RX_DROPPED     // received while halted
} ualink_dl_rx_result_e;

// First sector and number of sectors of each segment (Table 6-1)
function automatic int ualink_dl_seg_first(int seg);
  case (seg)
    0:       return 0;
    1:       return 32;
    2:       return 64;
    3:       return 96;
    default: return 127;
  endcase
endfunction

function automatic int ualink_dl_seg_sectors(int seg);
  case (seg)
    3:       return 31;
    4:       return 30;
    default: return 32;
  endcase
endfunction

function automatic bit [8:0] ualink_dl_next_seq(bit [8:0] seq_no);
  return (seq_no == UALINK_DL_SEQ_MAX) ? 9'd1 : seq_no + 9'd1;
endfunction

`endif // UALINK_DL_TYPES_SV
