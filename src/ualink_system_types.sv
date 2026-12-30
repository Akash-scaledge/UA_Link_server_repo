`ifndef UALINK_SYSTEM_TYPES_SV
`define UALINK_SYSTEM_TYPES_SV

// How the accelerators are connected
typedef enum {
  UALINK_DIRECT,        // two accelerators, port to port
  UALINK_SWITCHED       // through switches (not implemented yet)
} ualink_topology_e;

typedef enum {
  UALINK_ACCELERATOR,
  UALINK_SWITCH
} ualink_device_kind_e;

// Who plays a device
typedef enum {
  UALINK_VIP,           // this VIP plays the whole device
  UALINK_RTL_CORE,      // RTL with UPLI pins, the VIP supplies TL and DL (not implemented yet)
  UALINK_RTL_FULL       // RTL with TL and DL (not implemented yet)
} ualink_impl_e;

typedef enum {
  UALINK_LANE_200G,
  UALINK_LANE_100G
} ualink_lane_rate_e;

`endif // UALINK_SYSTEM_TYPES_SV
