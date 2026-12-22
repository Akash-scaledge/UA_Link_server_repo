
`ifndef UALINK_UPLI_ENUM_PKG_SV
`define UALINK_UPLI_ENUM_PKG_SV

package ualink_upli_enum_pkg;

// Request command types.
typedef enum logic [`UPLI_MAX_REQ_CMD_WIDTH-1:0] {

  // ---------------- Standard Commands ----------------
  UPLI_CMD_READ              = 6'h03,
  UPLI_CMD_WRITE             = 6'h28,
  UPLI_CMD_WRITE_FULL        = 6'h29,
  UPLI_CMD_WRITE_MESSAGE     = 6'h2A,
  UPLI_CMD_ATOMIC_RETURN     = 6'h30,
  UPLI_CMD_ATOMIC_NO_RETURN  = 6'h32

`ifdef UPLI_VENDOR_READ_CMDS
  ,
  `UPLI_VENDOR_READ_CMDS
`endif

`ifdef UPLI_VENDOR_WRITE_CMDS
  ,
  `UPLI_VENDOR_WRITE_CMDS
`endif

`ifdef UPLI_VENDOR_ATOMIC_CMDS
  ,
  `UPLI_VENDOR_ATOMIC_CMDS
`endif

} upli_reqcmd_e;

// Bifurgation Mode
typedef enum logic [1:0] {

  UPLI_BIF_X4_1 = 2'b00,
  UPLI_BIF_X2_2 = 2'b01,
  UPLI_BIF_X1_4 = 2'b10

} upli_bif_e;

// [parity] The 20 parity signals of the interface. Index of cfg.parity_err_inj
//          and of the error vectors of the parity checkers.
typedef enum int {
  UPLI_PAR_REQ_VLD               = 0,
  UPLI_PAR_REQ_ADDR              = 1,
  UPLI_PAR_REQ                   = 2,
  UPLI_PAR_REQ_CREDIT_VLD        = 3,
  UPLI_PAR_REQ_CREDIT            = 4,
  UPLI_PAR_ORIG_DATA_VLD         = 5,
  UPLI_PAR_ORIG_DATA             = 6,
  UPLI_PAR_ORIG_DATA_BYTE_EN     = 7,
  UPLI_PAR_ORIG_DATA_FIELDS      = 8,
  UPLI_PAR_ORIG_DATA_CREDIT_VLD  = 9,
  UPLI_PAR_ORIG_DATA_CREDIT      = 10,
  UPLI_PAR_WR_RSP_VLD            = 11,
  UPLI_PAR_WR_RSP                = 12,
  UPLI_PAR_WR_RSP_CREDIT_VLD     = 13,
  UPLI_PAR_WR_RSP_CREDIT         = 14,
  UPLI_PAR_RD_RSP_VLD            = 15,
  UPLI_PAR_RD_RSP_DATA           = 16,
  UPLI_PAR_RD_RSP                = 17,
  UPLI_PAR_RD_RSP_CREDIT_VLD     = 18,
  UPLI_PAR_RD_RSP_CREDIT         = 19
} upli_parity_e;

parameter int UPLI_PAR_NUM = 20;

typedef bit [UPLI_PAR_NUM-1:0] upli_parity_vec_t;

// Errors on these are UPLI Data Errors, on all others UPLI Control Errors (spec 3.1.2)
parameter upli_parity_vec_t UPLI_PAR_DATA_MASK = (1 << UPLI_PAR_ORIG_DATA) |
                                                 (1 << UPLI_PAR_ORIG_DATA_BYTE_EN) |
                                                 (1 << UPLI_PAR_RD_RSP_DATA);

endpackage: ualink_upli_enum_pkg

`endif // UALINK_UPLI_ENUM_PKG_SV
