#!/usr/bin/env perl
use strict;
use warnings;
use Math::Trig;

# ============================================================================
# PARAMETERS - Adjust these for your specific build
# ============================================================================

# Pickup dimensions (mm)
my $pickup_long = 70.2;        # Long dimension of pickup
my $pickup_short = 45;         # Short dimension of pickup

# Ring dimensions (mm)
my $ring_width_long = 3.5;     # Ring width on long sides
my $ring_width_short = 9.5;    # Ring width on short sides
my $pickup_gap = 0.5;          # Gap around pickup (added to each side)
my $stock_margin = 3;          # Waste between stock edge and finished ring
my $ring_outer_lo_x = $stock_margin;
my $ring_outer_hi_x = $stock_margin + (2 * $ring_width_short) + $pickup_long + (2 * $pickup_gap);
my $ring_outer_lo_y = $stock_margin;
my $ring_outer_hi_y = $stock_margin + (2 * $ring_width_long) + $pickup_short + (2 * $pickup_gap);

# Taper (heights at each LONG edge, mm from bottom of stock)
# These are the heights at the two LONG sides of the ring
my $taper_height_bottom = 13;  # Height at bottom long edge (Y = start)
my $taper_height_top = 10;     # Height at top long edge (Y = end)

# Stock parameters
my $blank_thickness = 20;      # Thickness of stock (mm)

# Tool parameters
my $tool_diameter = 3.175;     # 1/8" end mill in mm
my $tool_radius = $tool_diameter / 2;

# Screw parameters (defaults for #3 screw - measure and update)
my $screw_hole_dia = 2.4;      # Clearance hole diameter
my $screw_head_dia = 5.5;      # Screw head diameter
my $screw_head_height = 1.6;   # Screw head height (for countersink depth)

# Machine parameters (adjusted for ebony)
my $spindle_speed = 18000;     # RPM
my $feed_rate = 500;           # Cutting feed rate (mm/min) - conservative for ebony
my $plunge_rate = 150;         # Plunge rate (mm/min) - slow for hard wood
my $safe_z_margin = 5;         # Safe Z above stock top
my $safe_z = $blank_thickness + $safe_z_margin;         

# Depth of cut parameters (for ebony)
my $max_depth_per_pass = 0.5;  # Maximum depth per pass for surfacing
my $helical_z_step = 0.5;      # Z step per revolution for helical hole milling

# ============================================================================
# CALCULATIONS
# ============================================================================

# Inner cutout dimensions (pickup + gap on all sides)
my $inner_long = $pickup_long + 2 * $pickup_gap;
my $inner_short = $pickup_short + 2 * $pickup_gap;

# Outer ring dimensions
my $outer_long = $inner_long + 2 * ($ring_width_long + $ring_width_short);
my $outer_short = $inner_short + 2 * $ring_width_short;

# Stock dimensions
my $stock_long = $outer_long + 2 * $stock_margin;
my $stock_short = $outer_short + 2 * $stock_margin;

# Center of workpiece
my $center_x = $stock_long / 2;
my $center_y = $stock_short / 2;

# Calculate taper slope (change in Z per unit Y)
my $taper_slope = ($taper_height_top - $taper_height_bottom) / $outer_short;

# Countersink depth (conical recess for screw head)
my $countersink_depth = $screw_head_height + 0.5; # Extra 0.5mm for clearance

# Calculate Z height for a given Y position
sub calc_z_at_y {
    my ($y) = @_;
    my $y_offset = $y - ($stock_margin);
    return $taper_height_bottom + ($taper_slope * $y_offset);
}

# ============================================================================
# OUTPUT FILE
# ============================================================================

my $filename = sprintf ("operation1_st%d_%d_%d.gcode", $blank_thickness, $taper_height_bottom, $taper_height_top);
open(my $fh, '>', "$filename") or die "Cannot open operation1.gcode: $!";

# Header
print $fh "; Operation 1: Surfacing and Holes\n";
print $fh "; Guitar Pickup Ring - Archtop\n";
print $fh "; Tool: ${tool_diameter}mm ball end mill\n";
print $fh ";\n";
print $fh "; Pickup: ${pickup_long}mm x ${pickup_short}mm\n";
print $fh "; Ring: ${outer_long}mm x ${outer_short}mm\n";
print $fh "; Stock: ${stock_long}mm x ${stock_short}mm x ${blank_thickness}mm\n";
print $fh ";\n";
print $fh "; Taper from Z=$taper_height_bottom (bottom) to Z=$taper_height_top (top)\n";
print $fh "; Max depth per pass: ${max_depth_per_pass}mm\n";
print $fh ";\n";
print $fh "G21 ; Millimeters\n";
print $fh "G90 ; Absolute positioning\n";
print $fh "G17 ; XY plane\n";
print $fh "M3 S$spindle_speed ; Start spindle\n";
print $fh "G4 P2 ; Wait for spindle\n";
print $fh "G0 Z$safe_z ; Safe height\n\n";

# ============================================================================
# SURFACING WITH TAPER - MULTIPLE PASSES
# ============================================================================

print $fh "; ===== SURFACING WITH TAPER =====\n";
print $fh "; Milling in Y direction with X stepover\n";
print $fh "; Multiple Z passes at ${max_depth_per_pass}mm per pass\n\n";

my $stepover = $tool_diameter * 0.4; # 40% stepover
my $start_x = $stock_margin;
my $end_x = $pickup_long + $stock_margin;
my $start_y = $stock_margin;
my $end_y = $pickup_short + $stock_margin;

# we are cutting like this
#
# Determine highest point on surface (for calculating number of passes)
my $max_surface_z = ($taper_height_bottom > $taper_height_top) ? $taper_height_bottom : $taper_height_top;

# Start from above the stock and work down
my $current_hi_y_z_level = $blank_thickness;
my $current_lo_y_z_level = $blank_thickness;
my $pass_num = 0;

# to make calculating easy always go full Y distance. Just decrease endpoint max_depth_per_pass
# until it gets to its target. The make it constant. When both are at target, we are done.
while (($current_hi_y_z_level > $taper_height_top) ||
       ($current_lo_y_z_level > $taper_height_bottom)) {
    $pass_num++;
    $current_hi_y_z_level -= $max_depth_per_pass;
    $current_lo_y_z_level -= $max_depth_per_pass;
    
    # Don't go below the highest point of the taper surface
    if ($current_hi_y_z_level < $taper_height_top) {
	$current_hi_y_z_level = $taper_height_top;
    }
    if ($current_lo_y_z_level < $taper_height_bottom) {
	$current_lo_y_z_level = $taper_height_bottom;
    }
    
    print $fh "; === Z-level pass $pass_num at Zhi=$current_hi_y_z_level Zlo=$current_lo_y_z_level ===\n";
    
    my $this_x = $ring_outer_lo_x;
    my $direction = 1; # 1 for forward (Y+), -1 for reverse (Y-)
    
    while ($this_x < ($ring_outer_hi_x + $stepover)) {
        if ($direction > 0) {
            # Forward pass (Y increasing)
            my $z_start = $current_lo_y_z_level;
            my $z_end = $current_hi_y_z_level;
            
            printf $fh "G0 X%.3f Y%.3f\n", $this_x, $ring_outer_lo_y;
            printf $fh "G1 Z%.3f F$plunge_rate\n", $z_start;
            printf $fh "G1 Y%.3f Z%.3f F$feed_rate\n", $ring_outer_hi_y, $z_end;
        } else {
            # Reverse pass (Y decreasing)
            my $z_start = $current_hi_y_z_level;
            my $z_end = $current_lo_y_z_level;
            
            printf $fh "G0 X%.3f Y%.3f\n", $this_x, $ring_outer_hi_y;
            printf $fh "G1 Z%.3f F$plunge_rate\n", $z_start;
            printf $fh "G1 Y%.3f Z%.3f F$feed_rate\n", $ring_outer_lo_y, $z_end;
        }
        
        print $fh "G0 Z$safe_z\n";
        $this_x += $stepover;
        $direction *= -1;
    }
    
    print $fh "\n";
}

# ============================================================================
# SCREW HOLES
# ============================================================================

print $fh "; ===== SCREW HOLES =====\n\n";

# Calculate corner hole positions (1.5mm from edge to screw head edge)
my $hole_inset = 1.5 + ($screw_head_dia / 2);
my @corner_holes = (
    [$ring_outer_lo_x + $hole_inset, $ring_outer_lo_y + $hole_inset],  # Bottom-left
    [$ring_outer_hi_x - $hole_inset, $ring_outer_lo_y + $hole_inset],  # Bottom-right
    [$ring_outer_hi_x - $hole_inset, $ring_outer_hi_y - $hole_inset],  # Top-right
    [$ring_outer_lo_x + $hole_inset, $ring_outer_hi_y - $hole_inset],  # Top-left
);

# Mill countersunk holes at corners
for my $i (0 .. $#corner_holes) {
    my ($hx, $hy) = @{$corner_holes[$i]};
    my $z_top = calc_z_at_y($hy);
    
    print $fh "; Countersunk hole " . ($i + 1) . " at X=$hx Y=$hy\n";
    
    # Mill the hole using helical interpolation
    my $hole_radius = $screw_hole_dia / 2;
    print $fh "G0 X$hx Y$hy Z$safe_z\n";
    
    # Helical plunge through the hole
    my $z = $z_top;
    
    while ($z > 0) {
        $z -= $helical_z_step;
        $z = 0 if $z < 0;
        
        for (my $a = 0; $a <= 360; $a += 10) {
            my $rad = deg2rad($a);
            my $x = $hx + $hole_radius * cos($rad);
            my $y = $hy + $hole_radius * sin($rad);
            printf $fh "G1 X%.3f Y%.3f Z%.3f F$feed_rate\n", $x, $y, $z;
        }
    }
    
    # Mill countersink (conical recess)
    print $fh "; Countersink recess\n";
    my $cs_radius = $screw_head_dia / 2;
    my $cs_z_top = $z_top;
    my $cs_z_bottom = $z_top - $countersink_depth;
    
    # Mill in steps from bottom of recess to top
    for (my $cz = $cs_z_bottom; $cz <= $cs_z_top; $cz += 0.5) {
        # Radius varies linearly with depth
        my $depth_ratio = ($cz - $cs_z_bottom) / $countersink_depth;
        my $cr = $hole_radius + ($cs_radius - $hole_radius) * $depth_ratio;
        
        print $fh "G0 X" . ($hx + $cr) . " Y$hy\n";
        print $fh "G1 Z$cz F$plunge_rate\n";
        
        for (my $a = 0; $a <= 360; $a += 10) {
            my $rad = deg2rad($a);
            my $x = $hx + $cr * cos($rad);
            my $y = $hy + $cr * sin($rad);
            printf $fh "G1 X%.3f Y%.3f F$feed_rate\n", $x, $y;
        }
    }
    
    print $fh "G0 Z$safe_z\n\n";
}

# Flat holes (centered on short sides, in middle of ring material)
my $flat_hole_x_left = $stock_margin + $ring_width_short / 2;
my $flat_hole_x_right = $ring_outer_hi_x - $ring_width_short / 2;
my $flat_hole_y = ($ring_outer_lo_y + $ring_outer_hi_y) / 2;

my @flat_holes = (
    [$flat_hole_x_left, $flat_hole_y],
    [$flat_hole_x_right, $flat_hole_y],
);

print $fh "; ===== FLAT HOLES (PICKUP MOUNTING) =====\n\n";

for my $i (0 .. $#flat_holes) {
    my ($hx, $hy) = @{$flat_holes[$i]};
    my $z_top = calc_z_at_y($hy);
    
    print $fh "; Flat hole " . ($i + 1) . " at X=$hx Y=$hy\n";
    
    # Mill the hole using helical interpolation
    my $hole_radius = $screw_hole_dia / 2;
    print $fh "G0 X$hx Y$hy Z$safe_z\n";
    
    my $z = $z_top;
    
    while ($z > 0) {
        $z -= $helical_z_step;
        $z = 0 if $z < 0;
        
        for (my $a = 0; $a <= 360; $a += 10) {
            my $rad = deg2rad($a);
            my $x = $hx + $hole_radius * cos($rad);
            my $y = $hy + $hole_radius * sin($rad);
            printf $fh "G1 X%.3f Y%.3f Z%.3f F$feed_rate\n", $x, $y, $z;
        }
    }
    
    print $fh "G0 Z$safe_z\n\n";
}

# ============================================================================
# FOOTER
# ============================================================================

print $fh "; ===== END OF OPERATION 1 =====\n";
print $fh "G0 Z$safe_z\n";
print $fh "M5 ; Stop spindle\n";
print $fh "G0 X0 Y0 ; Return to origin\n";
print $fh "M2 ; End program\n";

close($fh);
print "Operation 1 G-code written to operation1.gcode\n";
print "Stock size: ${stock_long}mm x ${stock_short}mm x ${blank_thickness}mm\n";
print "Ring size: ${outer_long}mm x ${outer_short}mm\n";
print "Taper: ${taper_height_bottom}mm (bottom) to ${taper_height_top}mm (top)\n";
print "Max depth per pass: ${max_depth_per_pass}mm\n";
print "Remember to set Z=0 at bottom of stock!\n";
