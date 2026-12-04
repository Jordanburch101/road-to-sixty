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
