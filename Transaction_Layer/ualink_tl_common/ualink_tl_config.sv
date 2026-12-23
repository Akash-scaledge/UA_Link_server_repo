`ifndef UALINK_TL_CONFIG_SV
`define UALINK_TL_CONFIG_SV

// The four TL credit classes (UALink 200 Rev 1.0, table 5-26)
typedef enum int {
  TL_CRD_REQ_CMD  = 0,   // requests
  TL_CRD_RSP_CMD  = 1,   // read and write responses
  TL_CRD_REQ_DATA = 2,   // 64-byte beats of write data / operands
  TL_CRD_RSP_DATA = 3    // 64-byte beats of read data
} tl_credit_class_e;

`define TL_CRD_NUM   4
`define TL_CRD_KINDS 5   // 0..3 = VC credit of VC 0..3, 4 = Pool credit
`define TL_CRD_POOL  4

// UPLI credit kind the receiving TL asks for when it drives a packet on UPLI.
// The TL Pool bit belongs to TL credits only (spec 5.9.1), so UPLI's is chosen here.
typedef enum { TL_UPLI_POOL, TL_UPLI_VC, TL_UPLI_ALTERNATE } tl_upli_credit_e;

// ----------------------------------------------------------------------------
// ualink_tl_config : settings of one TL (one per accelerator)
// ----------------------------------------------------------------------------
class ualink_tl_config extends uvm_object;

  `uvm_object_utils(ualink_tl_config)

  // TL flow control (spec 5.8). 0 = packets are sent without credits (debug).
  bit fc_enable = 1;

  // Buffers of this TL's receiver, given to the peer as initial credits:
  // [class][kind], kind 0..3 = VC, 4 = Pool.
  int unsigned init_credits[`TL_CRD_NUM][`TL_CRD_KINDS];

  // Clocks between a buffer becoming free and its credit being returned.
  int unsigned credit_return_delay = 0;

  // Test knobs. hold_return[class] = 1 keeps the credits of a class back while it is
  // set. drop_returns = n loses the next n returned CMD credits (negative test).
  bit          hold_return[`TL_CRD_NUM];
  int unsigned drop_returns = 0;

  tl_upli_credit_e upli_credit_kind = TL_UPLI_POOL;

  function new(string name = "ualink_tl_config");
    int unsigned v;
    super.new(name);
    init_credits[TL_CRD_REQ_CMD] [`TL_CRD_POOL] = 8;
    init_credits[TL_CRD_RSP_CMD] [`TL_CRD_POOL] = 8;
    init_credits[TL_CRD_REQ_DATA][`TL_CRD_POOL] = 16;
    init_credits[TL_CRD_RSP_DATA][`TL_CRD_POOL] = 16;
    if ($value$plusargs("TL_FC_OFF=%d", v) && v != 0) fc_enable = 0;
  endfunction

  // same number of credits of one kind for the CMD classes and the data classes
  function void set_credits(int kind, int unsigned cmd, int unsigned data);
    init_credits[TL_CRD_REQ_CMD] [kind] = cmd;
    init_credits[TL_CRD_RSP_CMD] [kind] = cmd;
    init_credits[TL_CRD_REQ_DATA][kind] = data;
    init_credits[TL_CRD_RSP_DATA][kind] = data;
  endfunction

endclass: ualink_tl_config

`endif // UALINK_TL_CONFIG_SV
