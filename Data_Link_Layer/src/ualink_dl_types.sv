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

// Flit header of a Command Flit: Ack or Replay Request (Table 6-15)
typedef struct packed {
  bit [2:0] op;            // [23:21]
  bit       payload;       // [20]
  bit [8:0] ack_req_seq;   // [19:11]
  bit [2:0] seq_lo;        // [10:8]
  bit [7:0] reserved_lo;   // [7:0]
} ualink_dl_cmd_hdr_t;

localparam bit [2:0] UALINK_DL_OP_ORIGINAL = 3'b000;
localparam bit [2:0] UALINK_DL_OP_REPLAY   = 3'b001;
localparam bit [2:0] UALINK_DL_OP_ACK      = 3'b010;
localparam bit [2:0] UALINK_DL_OP_REQUEST  = 3'b011;

// Link level replay (section 6.6). 0x1FF is the default of every sequence register.
localparam bit [8:0] UALINK_DL_SEQ_DEFAULT       = 9'h1FF;
localparam int       UALINK_DL_EXPLICIT_INTERVAL = 7;      // 6.6.5.6, 6.6.6.7

localparam int       UALINK_DL_REQUEST_COPIES    = 3;      // 6.6.1
localparam int       UALINK_DL_IGNORE_WINDOW     = 12;     // 6.6.6.3, in received flits
localparam int       UALINK_DL_AMBIGUOUS_LIMIT   = 7;      // 6.6.6.2, bad CRCs
localparam int       UALINK_DL_SEQ_WINDOW        = 256;    // range checks of 6.6.6.3

// DL link states (section 6.7.1)
localparam int UALINK_DL_UP_NOPS_SENT     = 10;   // DL NOP to DL Up
localparam int UALINK_DL_UP_FLITS_RCVD    = 2;    // DL NOP to DL Up, consecutive
localparam int UALINK_DL_DOWN_CTRL_FLITS  = 4;    // DL Up to DL Idle, consecutive

// One DL Flit is one RS codeword, 5120 bits: ten ticks of 512 bits
localparam int UALINK_DL_TICKS_PER_FLIT = 10;

typedef enum bit [1:0] {
  UALINK_DL_FAULT,         // state after reset
  UALINK_DL_IDLE,
  UALINK_DL_NOP,
  UALINK_DL_UP
} ualink_dl_state_e;

typedef enum {
  UALINK_DL_WHY_RESET,
  UALINK_DL_WHY_NO_FAULT,
  UALINK_DL_WHY_ENABLED,
  UALINK_DL_WHY_FLITS,          // ten NOP Flits sent, two DL Flits received
  UALINK_DL_WHY_LOCAL_FAULT,
  UALINK_DL_WHY_REMOTE_FAULT,
  UALINK_DL_WHY_CTRL_FLITS,     // four consecutive control flits
  UALINK_DL_WHY_CONTAINMENT,
  UALINK_DL_WHY_ACK_TIMEOUT
} ualink_dl_link_reason_e;

// What the receiver did with a flit in Release 2 mode, for coverage
typedef enum {
  UALINK_DL_LLR_ACCEPT,         // expected number
  UALINK_DL_LLR_RECOVER,        // expected number, ends the Rx replay state
  UALINK_DL_LLR_BAD_CRC,
  UALINK_DL_LLR_UNEXPECTED,     // starts the Rx replay state
  UALINK_DL_LLR_DROP,           // dropped in the replay or ambiguous state
  UALINK_DL_LLR_LIMIT           // dropped, and the Replay Requests are sent again
} ualink_dl_llr_result_e;

// What the RS reports to the DL
typedef enum {
  UALINK_DL_RS_NO_FAULT,
  UALINK_DL_RS_LOCAL_FAULT,
  UALINK_DL_RS_REMOTE_FAULT,
  UALINK_DL_RS_CTRL_FLIT        // a control flit was received in this codeword slot
} ualink_dl_rs_ind_e;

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

// (to - from) % 511 of section 6.6.6, for sequence numbers 1 to 511
function automatic int unsigned ualink_dl_seq_distance(bit [8:0] from_seq, bit [8:0] to_seq);
  int d = int'(to_seq) - int'(from_seq);
  return (d < 0) ? d + UALINK_DL_SEQ_MAX : d;
endfunction

`endif // UALINK_DL_TYPES_SV
