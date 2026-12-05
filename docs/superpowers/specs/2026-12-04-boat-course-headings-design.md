# Boat courses follow each trip's recorded heading (#14)

**Intent.** A boat trip's dotted course should carry on from where the
recorded path stopped, in the direction the boat was sailing, and come in to
where recording started again along the boat's arrival line. Today it leaves
`a` pointed at whatever waypoint comes next, and it sometimes turns back.

**Goals.** The course leaves `a` along the departure heading and reaches `b`
along the arrival heading. No turning back to a waypoint the boat has passed.

**Non-goals.** Redrawing `COURSES`; drawing `dupe` trips; zeppelins (no course,
they keep the arc); hearthstone and teleport lanes (`SeaLane`).

**Anti-goal.** Routes with no heading data must look exactly as they do now.

**Constraints.** Map.lua is near Lua's 200-local limit, so the logic lives in
Routes.lua. Nothing saved changes: no `DATA_VERSION` bump.

## Approaches

1. **Each trip's own headings (picked).** Works on every route, no new data.
2. Redraw `COURSES`: dropped. Departure data exists for only 10 routes, and it
   still wouldn't meet each trip's own ends.
3. Both: deferred. Revisit if the middle of a course still looks wrong.

## Design

- `ns.BoatHeading(xs, ys, first, step, pierX, pierY)` in Routes.lua (world
  yards) walks the recorded path from the trip's end until 100 yards away,
  never past the point nearest the pier (the boat stops at the pier, so
  anything after it is the walk off). It returns that point, or nil if the
  path has no other point.
- Map.lua calls it for the last segment before the loading screen (backwards)
  and the first after it (forwards), converts both to map units and passes
  them to `BoatTrip`.
- `BoatTrip` takes two optional arguments, `aBefore` and `bAfter`; on `flip`
  they swap. `CourseCurve` sets the spline's phantom end points from the
  headings, so the curve leaves and arrives along them. (Built first as guide
  points 10% of the way out; those left the curve 15 to 28 degrees off, as
  the short end piece took the long tangent at the guide.)
- A waypoint is kept only if it lies between `a` and `b` on the pier-to-pier
  curve (as now). Of those, the ones next to an end that lie behind it on its
  heading and nearer the pier than the end are dropped: the boat has passed
  them. (A plain "behind the end" rule dropped whole courses that turn right
  round after the loading screen, such as Auberdine to Stormwind leaving
  west, found in review with the issue's recorded bearings.)
- The dots' anchor stays the middle waypoint; if that waypoint is dropped,
  dots count from the curve's middle, as today.
- Tests in `tests/routes_test.lua`. CHANGELOG: a Fixed line under `## 1.23.1`.

**Left to the builder.** The 100 yards, to be tuned
once Jordan sees it in game.

**Courses crossing at a harbour (review, 2026-12-05).** Seen in game at
Menethil Harbor: the courses in from Auberdine and from Theramore crossed off
the harbour, and the one from Auberdine looped. Replaying a real journey's
twenty trips over ten routes through `BoatTrip` (world map placement from the
client's UiMapAssignment) found these near harbours, and a knot at
Gadgetzan's end. Three changes:
- `CourseCurve` is a centripetal Catmull-Rom (knots by the square root of
  each piece's length), as Hermite pieces whose end tangents take the
  headings. The uniform spline knotted where a short piece met a long one.
- At each end, at most one waypoint within 3% of the map's width that is
  more than 45 degrees off the boat's heading is left out: a harbour mouth
  the recorded line already took the boat past another way. Courses into one
  harbour share it, so reaching for it and back is what crossed them.
- From each end the course turns as a ship would: round a circle of fixed
  radius (8 units of the 1002 wide map, about 360 yards) on the side of the
  next point, from the boat's heading until it heads straight at that point,
  drawn as an exact arc with the spline starting along it. Without it the
  curve looped past the end (Booty Bay) or, held to 60 degrees of the next
  point's way, made corners Jordan found no boat could make; a short lead
  along the heading before turning was as sharp. Only where the next point
  is inside the circle does the 60 degree hold still apply.

With all three, no course loops or crosses another near a harbour, except
where boats out of Auberdine turn round from the south-west to head north,
across the courses coming in: the paths of ships, not loops or corners. Without either rule, or with a turn limit of 75, Menethil's crossed
again; at 60 the course from Theramore still climbed 48 degrees off its
heading to the harbour mouth; under 40, Ratchet's and Booty Bay's crossed.

**Courses merging (review, 2026-12-05).** Jordan asked that courses
going the same way merge as soon as they can. Between the first and last
waypoints it keeps, a trip now follows the course's own pier-to-pier curve
rather than a spline through its own points, so trips sharing waypoints are
one line there (each spline had bent the shared waypoints a little
differently, by its own ends, and side by side they showed as a band out of
Auberdine). Each end joins that curve along its way; where a waypoint was
left out, it joins at the first point from that waypoint on that lies ahead
and within 20 degrees of the course's way, rather than running on to the
next waypoint beside the trips that kept it. Southshore's course to
Auberdine takes Stormwind's waypoint north of Kalimdor (0.27, 0.17, from
0.165), so the two share their last three.
