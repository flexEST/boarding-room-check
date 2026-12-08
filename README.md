# Boarding Room Check

Audit a field-trip rooming list before handing it to a venue. This offline Perl CLI compares an anonymized roster, a bed inventory, and room assignments. It flags overbooked rooms, insufficient accessible bed capacity, missing supervision, missing people, and duplicate or conflicting assignments.

## Run

Requires Perl 5.26+ with the standard core modules. No dependencies to download.

```sh
perl room-check.pl --input examples/plan.json
perl room-check.pl --input examples/review.json
prove t
```

The clean example puts three students and a chaperone in North; a fourth student and another chaperone occupy South. The review example has nine findings, including an unassigned student, a shared chaperone, and too few accessible beds in South. Input is never modified. The JSON report is written to standard output; errors in the input format are written to standard error.

## Input format

| Field | Description |
| --- | --- |
| `students_per_chaperone` | Positive maximum number of students per chaperone **in the same room**. |
| `roster` | Objects with a unique `id`, role `student` or `chaperone`, and boolean `needs_accessible_bed`. |
| `rooms` | Objects with a unique `id`, positive `beds`, and `accessible_beds` between zero and total beds. |
| `assignments` | Objects with a `person` roster ID and a `room` ID. |

IDs start with an ASCII letter and use letters, digits, periods, underscores, or hyphens. Use local aliases, not real names or sensitive accessibility details, in inputs and published reports.

## Interpreting results

- Every occupant takes one bed. An exact repeated assignment row is reported but never inflates occupancy.
- A person listed in two rooms consumes a bed in each until the conflict is resolved. Chaperones assigned to multiple valid rooms count for capacity, but do not satisfy supervision in any room.
- Students require `ceil(student_count / students_per_chaperone)` unambiguously assigned chaperones. Empty or adult-only rooms require none.
- Accessible beds are counted as a subset of total beds; the tool tracks how many occupants need one, not specific facilities or placements.
- Unknown references don't count as valid assignments. A known roster member whose only assignment names a nonexistent room is also reported as unassigned.
- Exit status is **0** for a clean result, **1** for an audit finding, and **2** for an unreadable or malformed plan.

This is a review aid for trips whose policy requires in-room supervision. It does not assign rooms, determine compliance with school policy, validate staff qualifications, or replace the organizer's review of venue accessibility.

MIT licensed.
