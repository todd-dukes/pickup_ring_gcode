#!/usr/bin/env perl
use strict;
use warnings;
use Math::Trig;

# ============================================================================
# PARAMETERS - MUST MATCH OPERATION 1
# ============================================================================

# Pickup dimensions (mm)
my $pickup_long = 70.2;        # Long dimension of pickup
my $pickup_short = 45;         # Short dimension of pickup

# Ring dimensions (mm)
my $ring_width_long = 3.5;     # Ring width on long sides
my $ring_width_short = 9.5;    # Ring width on short sides
my $pickup_gap = 0.5;          # Gap around pickup (added to each side)
my $stock_margin = 3;          # Waste between stock edge and finished ring

# Taper (heights at each LONG edge, mm from bottom of stock)
# These are the heights at the two LONG sides of the ring
my $taper_height_bottom = 13;  # Height at bottom long edge (Y = start)
my $taper_height_top = 10;     # Height at top long edge (Y = end)

# Stock parameters
my $blank_thickness = 20;      # Thickness of stock (mm)

# Tool parameters
my $tool_diameter = 3.175;     # 1/8" end mill in mm
my $tool_radius = $tool_diameter / 2;
my $out_rad = $tool_diameter;  # radius for outside edge.

# Machine parameters (adjusted for ebony)
my $spindle_speed = 18000;     # RPM
my $feed_rate = 500;           # Cutting feed rate (mm/min) - conservative for ebony
my $plunge_rate = 150;         # Plunge rate (mm/min) - slow for hard wood
my $safe_z_margin = 5;
my $safe_z = $blank_thickness + $safe_z_margin;                # Safe Z above stock top

# Depth of cut per pass (conservative for ebony)
my $max_depth_per_pass = 0.5;  # mm per pass - shallow for hard wood

# ============================================================================
# CALCULATIONS
# ============================================================================

# Inner cutout dimensions (pickup + gap on all sides)
my $inner_long = $pickup_long + (2 * $pickup_gap);
my $inner_short = $pickup_short + (2 * $pickup_gap);

# Outer ring dimensions
my $outer_long = $inner_long + (2 * $ring_width_short);
my $outer_short = $inner_short + (2 * $ring_width_long);

my $ring_inner_lo_x = $stock_margin + $ring_width_short;
my $ring_inner_hi_x = $stock_margin + $ring_width_short + $pickup_long + (2 * $pickup_gap);
my $ring_inner_lo_y = $stock_margin + $ring_width_long;
my $ring_inner_hi_y = $stock_margin + $ring_width_long + $pickup_short + (2 * $pickup_gap);

my $ring_outer_lo_x = $stock_margin;
my $ring_outer_hi_x = $stock_margin + (2 * $ring_width_short) + $pickup_long + (2 * $pickup_gap);
my $ring_outer_lo_y = $stock_margin;
my $ring_outer_hi_y = $stock_margin + (2 * $ring_width_long) + $pickup_short + (2 * $pickup_gap);

# Stock dimensions
my $stock_long = $outer_long + 2 * $stock_margin;
my $stock_short = $outer_short + 2 * $stock_margin;

# Center of finished part
my $center_x = (($ring_outer_hi_x - $ring_outer_lo_x) / 2) + $stock_margin;
my $center_y = (($ring_outer_hi_y - $ring_outer_lo_y) / 2) + $stock_margin;

# Calculate taper slope (change in Z per unit Y)
my $taper_slope = ($taper_height_top - $taper_height_bottom) / $outer_short;

# Calculate Z height for a given Y position
sub calc_z_at_y {
    my ($y) = @_;
    my $y_offset = $y - ($stock_margin);
    return $taper_height_bottom + ($taper_slope * $y_offset);
}

# Corner radius for outer profile (minimum 1/8" = 3.175mm)
my $outer_corner_radius = ($tool_radius < 3.175) ? 3.175 : $tool_radius;

# Inner corner radius (natural from tool)
my $inner_corner_radius = $tool_radius;

# ============================================================================
# OUTPUT FILE
# ============================================================================

my $filename = sprintf ("operation2_st%d_%d_%d.gcode", $blank_thickness, $taper_height_bottom, $taper_height_top);
open(my $fh, '>', "$filename") or die "Cannot open operation2.gcode: $!";

# Header
print $fh "; Operation 2: Profile Cutting\n";
print $fh "; Guitar Pickup Ring - Archtop\n";
print $fh "; Tool: ${tool_diameter}mm ball end mill\n";
print $fh ";\n";
print $fh "; Inner cutout: ${inner_long}mm x ${inner_short}mm\n";
print $fh "; Outer profile: ${outer_long}mm x ${outer_short}mm\n";
print $fh "; Taper from Z=$taper_height_bottom (bottom) to Z=$taper_height_top (top)\n";
print $fh "; Max depth per pass: ${max_depth_per_pass}mm\n";
print $fh ";\n";
print $fh "; WORKPIECE MUST BE SCREWED DOWN BEFORE RUNNING\n";
print $fh ";\n";
print $fh "G21 ; Millimeters\n";
print $fh "G90 ; Absolute positioning\n";
print $fh "G17 ; XY plane\n";
print $fh "M3 S$spindle_speed ; Start spindle\n";
print $fh "G4 P2 ; Wait for spindle\n";
print $fh "G0 Z$safe_z ; Safe height\n\n";

# ============================================================================
# HELPER FUNCTIONS FOR ROUNDED RECTANGLES
# ============================================================================

# Generate points for a rounded rectangle path
# center_x, center_y, length, width, corner_radius, is_inner (true for pocket)
sub rounded_rect_path {
    my ($cx, $cy, $len, $wid, $cr, $is_inner) = @_;
    my @points;
    
    # Half dimensions
    my $hl = $len / 2;
    my $hw = $wid / 2;
    
    # Adjust for tool radius
    my $offset = $is_inner ? $tool_radius : -$tool_radius;
    $hl += $offset;
    $hw += $offset;
    $cr += $offset if $is_inner;
    $cr -= $offset if !$is_inner;
    
    # Starting point (right side, middle)
    push @points, [$cx + $hl - $cr, $cy - $hw + $cr];
    
    # Bottom right corner
    for (my $a = 270; $a <= 360; $a += 5) {
        my $rad = deg2rad($a);
        my $x = $cx + $hl - $cr + $cr * cos($rad);
        my $y = $cy - $hw + $cr + $cr * sin($rad);
        push @points, [$x, $y];
    }
    
    # Right edge
    push @points, [$cx + $hl, $cy + $hw - $cr];
    
    # Top right corner
    for (my $a = 0; $a <= 90; $a += 5) {
        my $rad = deg2rad($a);
        my $x = $cx + $hl - $cr + $cr * cos($rad);
        my $y = $cy + $hw - $cr + $cr * sin($rad);
        push @points, [$x, $y];
    }
    
    # Top edge
    push @points, [$cx - $hl + $cr, $cy + $hw];
    
    # Top left corner
    for (my $a = 90; $a <= 180; $a += 5) {
        my $rad = deg2rad($a);
        my $x = $cx - $hl + $cr + $cr * cos($rad);
        my $y = $cy + $hw - $cr + $cr * sin($rad);
        push @points, [$x, $y];
    }
    
    # Left edge
    push @points, [$cx - $hl, $cy - $hw + $cr];
    
    # Bottom left corner
    for (my $a = 180; $a <= 270; $a += 5) {
        my $rad = deg2rad($a);
        my $x = $cx - $hl + $cr + $cr * cos($rad);
        my $y = $cy - $hw + $cr + $cr * sin($rad);
        push @points, [$x, $y];
    }
    
    # Bottom edge back to start
    push @points, [$cx + $hl - $cr, $cy - $hw];
    
    return @points;
}

# ============================================================================
# INNER POCKET (PICKUP CUTOUT)
# ============================================================================

print $fh "; ===== INNER POCKET (PICKUP CUTOUT) =====\n\n";

# Get Z range for the cut - use center Y as reference
my $z_top = $blank_thickness;
my $z_bottom = 0;

# Calculate number of passes
my $num_passes = int(($z_top - $z_bottom) / $max_depth_per_pass) + 1;
my $actual_doc = ($z_top - $z_bottom) / $num_passes;

print $fh "; Cutting inner pocket in $num_passes passes\n";
print $fh "; Depth per pass: $actual_doc mm\n\n";

print $fh "G0 Z$safe_z ; Safe height\n\n";
printf $fh "G0 X%.3f Y%.3f\n", $ring_inner_lo_x, $ring_inner_lo_y;

# calculate tool path from ring dimensions
my $tool_inner_lo_x = $ring_inner_lo_x - $tool_radius;
my $tool_inner_hi_x = $ring_inner_hi_x + $tool_radius;
my $tool_inner_lo_y = $ring_inner_lo_y - $tool_radius;
my $tool_inner_hi_y = $ring_inner_hi_y + $tool_radius;

for (my $pass = 1; $pass <= $num_passes; $pass++) {
    my $z_current = $z_top - ($actual_doc * $pass);
    $z_current = $z_bottom if $z_current < $z_bottom;
    
    print $fh "; Pass $pass at Z=$z_current\n";
    
    # for inner pocket radius will just be tool radius.
    printf $fh "G1 Z%.3f F$plunge_rate\n", $z_current;
    
    # Cut the path
    printf $fh "G1 X%.3f Y%.3f\n", $ring_inner_hi_x, $ring_inner_lo_y;
    printf $fh "G1 X%.3f Y%.3f\n", $ring_inner_hi_x, $ring_inner_hi_y;
    printf $fh "G1 X%.3f Y%.3f\n", $ring_inner_lo_x, $ring_inner_hi_y;
    printf $fh "G1 X%.3f Y%.3f\n", $ring_inner_lo_x, $ring_inner_lo_y;
}

print $fh "G0 Z$safe_z\n\n";

# ============================================================================
# OUTER PROFILE
# ============================================================================

print $fh "; ===== OUTER PROFILE =====\n\n";

# Reset for outer cut
$num_passes = int(($z_top - $z_bottom) / $max_depth_per_pass) + 1;
$actual_doc = ($z_top - $z_bottom) / $num_passes;

print $fh "; Cutting outer profile in $num_passes passes\n";
print $fh "; Depth per pass: $actual_doc mm\n\n";

print $fh "G0 Z$safe_z ; Safe height\n\n";
printf $fh "G0 X%.3f Y%.3f\n", $ring_outer_lo_x, $ring_outer_lo_y;

#first just cut square
# calculate tool path from ring dimensions
my $tool_outer_lo_x = $ring_outer_lo_x - $tool_radius;
my $tool_outer_hi_x = $ring_outer_hi_x + $tool_radius;
my $tool_outer_lo_y = $ring_outer_lo_y - $tool_radius;
my $tool_outer_hi_y = $ring_outer_hi_y + $tool_radius;
my $corner_x1 = $tool_outer_lo_x + $out_rad;
my $corner_y1 = $tool_outer_lo_y + $out_rad;
my $corner_x2 = $tool_outer_hi_x - $out_rad;
my $corner_y2 = $tool_outer_hi_y - $out_rad;

printf $fh "G1 X%.3f Y%.3f\n", $corner_x1, $tool_outer_lo_y;

for (my $pass = 1; $pass <= $num_passes; $pass++) {
    my $z_current = $z_top - ($actual_doc * $pass);
    $z_current = $z_bottom if $z_current < $z_bottom;
    
    print $fh "; Pass $pass at Z=$z_current\n";
    
    printf $fh "G1 Z%.3f F$plunge_rate\n", $z_current;
    
    # for outer pocket radius will be $out_rad.

    #start at bottom-lef corner, just before the arc
    printf $fh "G1 X%.3f Y%.3f\n", $corner_x1, $tool_outer_lo_y;

    # bottom side + bottom_right corner arc
    printf $fh "G1 X%.3f Y%.3f\n", $corner_x2, $tool_outer_lo_y;
    printf $fh "G3 X%.3f Y%.3f I0.0 J%.3f\n", $tool_outer_hi_x, $corner_y1, $out_rad; #arc to right-bottom

    # right side + top right corner arc
    printf $fh "G1 X%.3f Y%.3f\n", $tool_outer_hi_x, $corner_y2;
    printf $fh "G3 X%.3f Y%.3f I-%.3f J0.0\n", $corner_x2, $tool_outer_hi_y, $out_rad;

    # Top side + top-left corner arc
    printf $fh "G1 X%.3f Y%.3f\n", $corner_x1, $tool_outer_hi_y;
    printf $fh "G3 X%.3f Y%.3f I0.0 J-%.3f\n", $tool_outer_lo_x, $corner_y2, ($out_rad);

    # Left side + bottom-left corner arc
    printf $fh "G1 X%.3f Y%.3f\n", $tool_outer_lo_x, $corner_y1;
    printf $fh "G3 X%.3f Y%.3f I%.3f J0.0\n", $corner_x1, $tool_outer_lo_y, ($out_rad);
    
}
print $fh "G0 Z$safe_z\n\n";

# ============================================================================
# FOOTER
# ============================================================================

print $fh "; ===== END OF OPERATION 2 =====\n";
print $fh "G0 Z$safe_z\n";
print $fh "M5 ; Stop spindle\n";
print $fh "G0 X0 Y0 ; Return to origin\n";
print $fh "M2 ; End program\n";

close($fh);
print "Operation 2 G-code written to operation2.gcode\n";
print "Inner cutout: ${inner_long}mm x ${inner_short}mm\n";
print "Outer profile: ${outer_long}mm x ${outer_short}mm\n";
print "Taper: ${taper_height_bottom}mm (bottom) to ${taper_height_top}mm (top)\n";
print "Max depth per pass: ${max_depth_per_pass}mm\n";
print "Remember: Workpiece MUST be screwed down before running!\n";
