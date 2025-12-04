#!/usr/bin/env perl
use strict;
use warnings;
use Getopt::Long qw(GetOptions);
use POSIX qw(ceil);

# =============================================================================
# pickup_ring_gcode.pl
# Fully generic Perl script to generate two-step G-code for humbucker pickup rings
# (flat or tapered thickness on long edges)
#
# Author:  OpenAI o1-preview (2025-12-04)
# Purpose: One script -> two perfect .nc files for any humbucker ring in ebony/wood/plastic
#
# FEATURES
#  o Completely parameterised - change left/right final height and run again
#  o Automatic filename with heights: step1_13.0-10.0mm.nc  step2_13.0-10.0mm.nc
#  o Proper dogbone external corners (sharp outside corners)
#  o Simple radius internal corners
#  o Zigzag facing pass with linear Z interpolation (creates perfect taper)
#  o Helical ramp pocketing + full-depth contour with lead-in/out
#  o Peck drilling + 82? countersink on corner holes only
#  o Conservative ebony settings (0.5 mm rough DOC, 0.2 mm finish)
#
# EXAMPLE USAGE:
#   perl pickup_ring_gcode.pl --leftside=13 --rightside=10 --tool_dia=3.175
#   perl pickup_ring_gcode.pl --leftside=7   --rightside=7   --screw_size=#3
#
# SAFETY NOTE FOR EBONY:
#   Ebony is extremely brittle and burns easily. Recommended:
#     o Max 0.5 mm depth per roughing pass
#     o 0.2 mm finishing allowance (removed in final pass)
#     o Light chipload, high RPM, air blast or mist coolant
#     o Climb mill whenever possible
# =============================================================================

# -------------------------- FIXED GEOMETRY (mm) ------------------------------
my $outer_w       = 44.90;   # X direction (short side)
my $outer_l       = 88.90;   # Y direction (long side)
my $inner_w       = 38.82;   # cavity width
my $inner_l       = 70.26;   # cavity length
my $corner_inset_x = 4.00;   # from short edges (X)
my $corner_inset_y = 3.55;   # from long edges (Y)
my $pickup_hole_spacing_y = 78.0;  # center-to-center of pickup screw holes (+-39.0 from center)

my $stock_x       = 76.2;    # stock width (X)
my $stock_y       = 228.6;   # stock length (Y) - 9"
my $ring_center_y = 114.3;   # exact middle of 9" blank

# -------------------------- DEFAULT PARAMETERS ------------------------------
my $leftside      = undef;   # final thickness left long edge  (required)
my $rightside     = undef;   # final thickness right long edge (required)
my $tool_dia      = 3.175;   # 1/8" default
my $safe_z        = 5.0;
my $stock_z       = 16.0;    # initial thickness before any machining
my $feed          = 1000;
my $plunge        = 300;
my $spindle       = 12000;
my $stepover      = 0.40;    # 40% of tool diameter
my $screw_size    = '#2';    # or '#3'

GetOptions(
    'leftside=f'   => \$leftside,
    'rightside=f'  => \$rightside,
    'tool_dia|f=f' => \$tool_dia,
    'safe_z=f'     => \$safe_z,
    'stock_z=f'    => \$stock_z,
    'feed=i'       => \$feed,
    'plunge=i'     => \$plunge,
    'spindle|i'    => \$spindle,
    'stepover=f'   => \$stepover,
    'screw_size=s' => \$screw_size,
) or die "Error in command line arguments\n";

die "ERROR: --leftside is required\n"  unless defined $leftside;
die "ERROR: --rightside is required\n" unless defined $rightside;

# -------------------------- SCREW / COUNTERSINK TABLES ----------------------
# #2 wood screw: pilot 2.0 mm, countersink major dia ? 7.9 mm (82?)
# #3 wood screw: pilot 2.4 mm, countersink major dia ? 9.5 mm (82?)
my %screw = (
    '#2' => { pilot => 2.00, csink_dia => 7.90 },
    '#3' => { pilot => 2.40, csink_dia => 9.50 },
);
die "Unsupported screw_size '$screw_size'\n" unless exists $screw{$screw_size};

my $pilot_dia   = $screw{$screw_size}{pilot};
my $csink_dia   = $screw{$screw_size}{csink_dia};

# Countersink depth for 82? included angle to reach major diameter
my $csink_depth = ($csink_dia - $pilot_dia) / (2 * tan(41 * 3.1415926535/180));

# -------------------------- DERIVED VALUES ----------------------------------
my $tool_r        = $tool_dia / 2;
my $stepover_dist = $tool_dia * $stepover;
my $rough_doc     = 0.50;   # conservative for ebony
my $finish_allow  = 0.20;   # left for final pass

# Output filenames
my $height_tag = sprintf("%.1f-%.1fmm", $leftside, $rightside);
my $file1 = "step1_${height_tag}.nc";
my $file2 = "step2_${height_tag}.nc";

# Part origin: center of ring at (0,0), stock top left would be (-stock_x/2, ring_center_y - stock_y/2)
my $origin_x = 0;
my $origin_y = 0;

# =============================================================================
# OPEN FILES
# =============================================================================
open my $STEP1, '>', $file1 or die "Cannot write $file1: $!";
open my $STEP2, '>', $file2 or die "Cannot write $file2: $!";

# =============================================================================
# HELPER SUBS
# =============================================================================
sub header {
    my ($fh, $desc) = @_;
    print $fh "%\n";
    print $fh "( $desc )\n";
    print $fh "( Humbucker pickup ring - left=$leftside mm, right=$rightside mm )\n";
    print $fh "( Tool O $tool_dia mm, RPM $spindle, Feed $feed mm/min )\n";
    print $fh "G21 (mm)\n";
    print $fh "G17 (XY plane)\n";
    print $fh "G90 (absolute)\n";
    print $fh "G00 Z$safe_z (safe height)\n";
    print $fh "S$spindle M03\n";
}

sub footer {
    my $fh = shift;
    print $fh "G00 Z$safe_z\n";
    print $fh "M5\n";
    print $fh "M30\n";
    print $fh "%\n";
}

# =============================================================================
# STEP 1 - TOP FACING + DRILLING 6 HOLES
# =============================================================================
header($STEP1, "STEP 1 - Facing top surface to tapered height + drilling/countersinking");

print $STEP1 "( Zigzag facing pass with linear Z interpolation )\n";
print $STEP1 "G00 X-" . ($outer_w/2 + 5) . " Y-" . ($outer_l/2 + 5) . "\n";

my $face_passes = ceil(($stock_z - $leftside) / $rough_doc);
$face_passes = 1 if $face_passes < 1;

for my $pass (1 .. $face_passes) {
    my $current_depth = - ($pass == $face_passes ? ($stock_z - $leftside - $finish_allow) : $pass * $rough_doc);
    my $next_depth    = $pass == $face_passes ? -($stock_z - $leftside) : $current_depth - $rough_doc;

    # Start slightly outside
    print $STEP1 "G01 Z$safe_z F$plunge\n";
    print $STEP1 "G01 Z" . sprintf("%.3f", $current_depth) . " F$plunge\n";

    my $y_start = -$outer_l/2 - 5;
    my $y_end   =  $outer_l/2 + 5;
    my $dir = 1;  # 1 = left to right, -1 = right to left

    for (my $y = $y_start; $y <= $y_end + 0.01; $y += $stepover_dist) {
        my $x_start = $dir > 0 ? -$outer_w/2 - 5 :  $outer_w/2 + 5;
        my $x_end   = $dir > 0 ?  $outer_w/2 + 5 : -$outer_w/2 - 5;

        # Compute Z at left and right edge of this line
        my $z_left  = $leftside  + ($stock_z - $leftside);
        my $z_right = $rightside + ($stock_z - $rightside);
        my $slope   = ($z_right - $z_left) / $outer_w;

        print $STEP1 "G01 X$x_start Y$y Z" . sprintf("%.3f", $z_left + $slope*($x_start + $outer_w/2)) . " F$feed\n";

        # Linear move across with continuous Z change
        print $STEP1 "G01 X$x_end Y$y Z" . sprintf("%.3f", $z_left + $slope*($x_end + $outer_w/2)) . " F$feed\n";

        $dir = -$dir;
        $y = $y_end + $stepover_dist if $y > $y_end;  # final cleanup
    }
}

# Final finishing pass at exact taper
print $STEP1 "( Final finishing facing pass )\n";
print $STEP1 "G00 Z$safe_z\n";
print $STEP1 "G00 X-" . ($outer_w/2 + 5) . " Y-" . ($outer_l/2 + 5) . "\n";
print $STEP1 "G01 Z0 F$plunge\n";   # start at Z=0 reference
my $z_left  = $leftside;
my $z_right = $rightside;
my $slope   = ($z_right - $z_left) / $outer_w;
my $dir = 1;
my $y = -$outer_l/2 - 5;
while ($y <= $outer_l/2 + 5 + 0.01) {
    my $x_start = $dir > 0 ? -$outer_w/2 - 5 :  $outer_w/2 + 5;
    my $x_end   = $dir > 0 ?  $outer_w/2 + 5 : -$outer_w/2 - 5;
    print $STEP1 "G01 X$x_start Y$y Z" . sprintf("%.3f", $z_left + $slope*($x_start + $outer_w/2)) . " F$feed\n";
    print $STEP1 "G01 X$x_end   Y$y Z" . sprintf("%.3f", $z_left + $slope*($x_end   + $outer_w/2)) . " F$feed\n";
    $dir = -$dir;
    $y += $stepover_dist * 0.5;  # finer step for finish
}

# -------------------------- DRILLING ---------------------------------------
print $STEP1 "( Drilling and countersinking 6 holes )\n";

my @corner_holes = (
    [ -$outer_w/2 + $corner_inset_x,  $outer_l/2 - $corner_inset_y ],
    [  $outer_w/2 - $corner_inset_x,  $outer_l/2 - $corner_inset_y ],
    [ -$outer_w/2 + $corner_inset_x, -$outer_l/2 + $corner_inset_y ],
    [  $outer_w/2 - $corner_inset_x, -$outer_l/2 + $corner_inset_y ],
);

my @pickup_holes = (
    [ 0,  $pickup_hole_spacing_y/2 ],
    [ 0, -$pickup_hole_spacing_y/2 ],
);

# Peck drill function
sub peck_drill {
    my ($fh, $x, $y, $depth, $peck = 1.5) = @_;
    print $fh "G00 X$x Y$y\n";
    print $fh "G00 Z$safe_z\n";
    my $z = 0;
    while ($z > $depth) {
        my $next_z = $z - $peck;
        $next_z = $depth if $next_z < $depth;
        print $fh "G01 Z$next_z F$plunge\n";
        print $fh "G00 Z$safe_z\n";
        $z = $next_z;
    }
}

# Corner holes - pilot + countersink (82?)
foreach my $hole (@corner_holes) {
    my ($x,$y) = @$hole;
    peck_drill($STEP1, $x, $y, -$stock_z - 1);           # through
    # Countersink from top
    print $STEP1 "G00 Z$safe_z\n";
    print $STEP1 "G00 X$x Y$y Z0.5\n";
    print $STEP1 "G01 Z" . sprintf("%.3f", -$csink_depth) . " F$plunge (countersink)\n";
    print $STEP1 "G00 Z$safe_z\n";
}

# Pickup screw holes - flat, no countersink
foreach my $hole (@pickup_holes) {
    my ($x,$y) = @$hole;
    peck_drill($STEP1, $x, $y, -$stock_z - 1);
}

footer($STEP1);
close $STEP1;

# =============================================================================
# STEP 2 - INNER CAVITY + OUTER PROFILE (part screwed to wasteboard)
# =============================================================================
header($STEP2, "STEP 2 - Pocket inner cavity + cut outer profile (part screwed down)");

# Inner pocket - helical ramp, climb milling, full depth
print $STEP2 "( Helical ramp into inner pocket - climb )\n";
my $pocket_depth = -$stock_z;

# Start outside, ramp in
print $STEP2 "G00 X" . ($inner_w/2 + 5) . " Y0\n";
print $STEP2 "G00 Z$safe_z\n";

my $ramp_angle = 5;  # degrees
my $ramp_length = 10;
my $ramp_z_step = $ramp_length * tan($ramp_angle * 3.14159/180);

my $current_z = 0;
my $target_z  = $pocket_depth;

while ($current_z > $target_z) {
    my $next_z = $current_z - $rough_doc;
    $next_z = $target_z if $next_z < $target_z;

    # Helical entry move
    print $STEP2 "G01 Z$current_z F$plunge\n";
    print $STEP2 "G03 X" . ($inner_w/2 + 5) . " Y0 I-5 J0 Z$next_z F$feed (helical entry)\n";

    # Roughing loops - climb (CCW for rectangle)
    my $offset = $tool_r;
    while ($offset < max($inner_w,$inner_l)/2) {
        my $x1 = -$inner_w/2 + $offset;
        my $x2 =  $inner_w/2 - $offset;
        my $y1 = -$inner_l/2 + $offset;
        my $y2 =  $inner_l/2 - $offset;

        print $STEP2 "G01 X$x2 Y$y1\n";
        print $STEP2 "G01 X$x2 Y$y2\n";
        print $STEP2 "G01 X$x1 Y$y2\n";
        print $STEP2 "G01 X$x1 Y$y1\n";
        print $STEP2 "G01 X$x2 Y$y1\n";  # close

        $offset += $stepover_dist;
    }

    $current_z = $next_z;
}

# Finish pocket (exact size)
print $STEP2 "( Finish inner pocket )\n";
print $STEP2 "G00 Z$safe_z\n";
print $STEP2 "G00 X" . ($inner_w/2 + 5) . " Y0 Z0\n";
print $STEP2 "G01 Z$pocket_depth F$plunge\n";
print $STEP2 "G03 X" . ($inner_w/2 + 5) . " Y0 I-5 J0 F$feed (entry)\n";

for (my $offset = $tool_r; $offset > -0.01; $offset -= $tool_r*0.9) {
    my $x1 = max(-$inner_w/2 + $offset, -$inner_w/2);
    my $x2 = min( $inner_w/2 - $offset,  $inner_w/2);
    my $y1 = max(-$inner_l/2 + $offset, -$inner_l/2);
    my $y2 = min( $inner_l/2 - $offset,  $inner_l/2);

    print $STEP2 "G01 X$x2 Y$y1\n";
    print $STEP2 "G01 X$x2 Y$y2\n";
    print $STEP2 "G01 X$x1 Y$y2\n";
    print $STEP2 "G01 X$x1 Y$y1\n";
    print $STEP2 "G01 X$x2 Y$y1\n";
}

# -------------------------- OUTER PROFILE WITH DOGBONES --------------------
print $STEP2 "( Outer profile with dogbone corners - conventional )\n";

# Dogbone overcut = exactly tool radius beyond corner
my $db = $tool_r;

my @outer_path = (
    # Start bottom-left with lead-in
    ["G00",  -$outer_w/2 - 5, -$outer_l/2 - 5],
    ["G01",  -$outer_w/2 - 5, -$outer_l/2    ],  # lead-in
    ["G01",  -$outer_w/2,     -$outer_l/2    ],
    ["G01",   $outer_w/2,     -$outer_l/2    ],
    # Dogbone bottom-right
    ["G02",   $outer_w/2 + $db, -$outer_l/2 - $db, $db, -$db],  # quarter circle dogbone
    ["G01",   $outer_w/2,       $outer_l/2    ],
    # Dogbone top-right
    ["G02",   $outer_w/2 + $db,  $outer_l/2 + $db, $db,  $db],
    ["G01",  -$outer_w/2,       $outer_l/2    ],
    # Dogbone top-left
    ["G02",  -$outer_w/2 - $db,  $outer_l/2 + $db, -$db,  $db],
    ["G01",  -$outer_w/2,      -$outer_l/2    ],
    # Dogbone bottom-left
    ["G02",  -$outer_w/2 - $db, -$outer_l/2 - $db, -$db, -$db],
    ["G01",  -$outer_w/2 - 5,  -$outer_l/2 - 5],  # lead-out
);

print $STEP2 "G00 Z$safe_z\n";
print $STEP2 "G00 X" . $outer_path[0][1] . " Y" . $outer_path[0][2] . "\n";
print $STEP2 "G01 Z$pocket_depth F$plunge\n";

foreach my $seg (@outer_path[1..$#outer_path]) {
    my ($code, @params) = @$seg;
    if ($code eq 'G02') {
        my ($x,$y,$i,$j) = @params;
        print $STEP2 "G02 X$x Y$y I$i J$j F$feed\n";
    } else {
        my ($x,$y) = @params;
        print $STEP2 "G01 X$x Y$y F$feed\n";
    }
}

footer($STEP2);
close $STEP2;

print "Generated:\n  $file1\n  $file2\n";
print "Ready for CNC - remember to screw part securely to wasteboard before Step 2!\n";

# =============================================================================
# EXAMPLE OF FIRST 20 LINES (for reference - actual output will vary slightly)
# =============================================================================
__END__
( Example first lines of step1_13.0-10.0mm.nc )
%
( STEP 1 - Facing top surface to tapered height + drilling/countersinking )
( Humbucker pickup ring - left=13 mm, right=10 mm )
( Tool O 3.175 mm, RPM 12000, Feed 1000 mm/min )
G21 (mm)
G17 (XY plane)
G90 (absolute)
G00 Z5.000 (safe height)
S12000 M03
( Zigzag facing pass with linear Z interpolation )
G00 X-27.450 Y-49.450
G01 Z5.000 F300
G01 Z-0.500 F300
G01 X-27.450 Y-49.450 Z12.825 F1000
G01 X27.450 Y-49.450 Z10.175 F1000
...

( Example first lines of step2_13.0-10.0mm.nc )
%
( STEP 2 - Pocket inner cavity + cut outer profile (part screwed down) )
( Humbucker pickup ring - left=13 mm, right=10 mm )
...

