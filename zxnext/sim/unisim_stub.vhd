-- Component declarations of the Xilinx primitives used by this project, for
-- the open-source flow (GHDL + Yosys): compiled into library "unisim" so the
-- primitives become black boxes that Yosys' synth_xilinx knows.
library ieee;
use ieee.std_logic_1164.all;

package vcomponents is

	component BUFG
	port (I : in std_ulogic; O : out std_ulogic);
	end component;

	component BUFGCE
	port (I : in std_ulogic; CE : in std_ulogic; O : out std_ulogic);
	end component;

	component OBUFDS
	port (I : in std_ulogic; O : out std_ulogic; OB : out std_ulogic);
	end component;

	component ODDR
	generic (
		DDR_CLK_EDGE	: string := "OPPOSITE_EDGE";
		INIT			: bit := '0';
		SRTYPE			: string := "SYNC"
	);
	port (
		Q	: out std_ulogic;
		C	: in std_ulogic;
		CE	: in std_ulogic;
		D1	: in std_ulogic;
		D2	: in std_ulogic;
		R	: in std_ulogic;
		S	: in std_ulogic
	);
	end component;

	component ICAPE2
	generic (
		ICAP_WIDTH		: string := "X32"
	);
	port (
		O		: out std_logic_vector(31 downto 0);
		CLK		: in std_ulogic;
		CSIB	: in std_ulogic;
		I		: in std_logic_vector(31 downto 0);
		RDWRB	: in std_ulogic
	);
	end component;

	component MMCME2_BASE
	generic (
		BANDWIDTH			: string := "OPTIMIZED";
		CLKFBOUT_MULT_F		: real := 5.0;
		CLKFBOUT_PHASE		: real := 0.0;
		CLKIN1_PERIOD		: real := 0.0;
		CLKOUT0_DIVIDE_F	: real := 1.0;
		CLKOUT0_DUTY_CYCLE	: real := 0.5;
		CLKOUT0_PHASE		: real := 0.0;
		CLKOUT1_DIVIDE		: integer := 1;
		CLKOUT1_DUTY_CYCLE	: real := 0.5;
		CLKOUT1_PHASE		: real := 0.0;
		CLKOUT2_DIVIDE		: integer := 1;
		CLKOUT2_DUTY_CYCLE	: real := 0.5;
		CLKOUT2_PHASE		: real := 0.0;
		CLKOUT3_DIVIDE		: integer := 1;
		CLKOUT3_DUTY_CYCLE	: real := 0.5;
		CLKOUT3_PHASE		: real := 0.0;
		CLKOUT4_CASCADE		: boolean := FALSE;
		CLKOUT4_DIVIDE		: integer := 1;
		CLKOUT4_DUTY_CYCLE	: real := 0.5;
		CLKOUT4_PHASE		: real := 0.0;
		CLKOUT5_DIVIDE		: integer := 1;
		CLKOUT5_DUTY_CYCLE	: real := 0.5;
		CLKOUT5_PHASE		: real := 0.0;
		CLKOUT6_DIVIDE		: integer := 1;
		CLKOUT6_DUTY_CYCLE	: real := 0.5;
		CLKOUT6_PHASE		: real := 0.0;
		DIVCLK_DIVIDE		: integer := 1;
		REF_JITTER1			: real := 0.0;
		STARTUP_WAIT		: boolean := FALSE
	);
	port (
		CLKFBOUT	: out std_ulogic;
		CLKFBOUTB	: out std_ulogic;
		CLKOUT0		: out std_ulogic;
		CLKOUT0B	: out std_ulogic;
		CLKOUT1		: out std_ulogic;
		CLKOUT1B	: out std_ulogic;
		CLKOUT2		: out std_ulogic;
		CLKOUT2B	: out std_ulogic;
		CLKOUT3		: out std_ulogic;
		CLKOUT3B	: out std_ulogic;
		CLKOUT4		: out std_ulogic;
		CLKOUT5		: out std_ulogic;
		CLKOUT6		: out std_ulogic;
		LOCKED		: out std_ulogic;
		CLKFBIN		: in std_ulogic;
		CLKIN1		: in std_ulogic;
		PWRDWN		: in std_ulogic;
		RST			: in std_ulogic
	);
	end component;

end package;
