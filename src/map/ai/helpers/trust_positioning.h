/*
===========================================================================

  Copyright (c) 2026 LandSandBoat Dev Teams

  This program is free software: you can redistribute it and/or modify
  it under the terms of the GNU General Public License as published by
  the Free Software Foundation, either version 3 of the License, or
  (at your option) any later version.

  This program is distributed in the hope that it will be useful,
  but WITHOUT ANY WARRANTY; without even the implied warranty of
  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
  GNU General Public License for more details.

  You should have received a copy of the GNU General Public License
  along with this program.  If not, see http://www.gnu.org/licenses/

===========================================================================
*/

#pragma once

#include <array>

namespace trust::positioning
{

struct Coverage
{
    unsigned urgent = 0;
    unsigned tank   = 0;
    unsigned allies = 0;
};

inline constexpr auto compareCoverage(const Coverage& lhs, const Coverage& rhs, unsigned spread) -> int
{
    const auto priorities = [spread](const Coverage& coverage) -> std::array<unsigned, 3>
    {
        if (spread == 1)
        {
            return { coverage.tank, coverage.urgent, coverage.allies };
        }
        if (spread == 2)
        {
            return { coverage.allies, coverage.urgent, coverage.tank };
        }
        return { coverage.urgent, coverage.tank, coverage.allies };
    };

    const auto left  = priorities(lhs);
    const auto right = priorities(rhs);
    for (unsigned i = 0; i < left.size(); ++i)
    {
        if (left[i] > right[i])
        {
            return 1;
        }
        if (left[i] < right[i])
        {
            return -1;
        }
    }
    return 0;
}

inline constexpr auto leashAllowsMovement(float masterDistance, float enemyDistance, float leash) -> bool
{
    return leash <= 0 || masterDistance > leash || enemyDistance > leash;
}

} // namespace trust::positioning
