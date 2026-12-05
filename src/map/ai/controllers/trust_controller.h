/*
===========================================================================

  Copyright (c) 2018 Darkstar Dev Teams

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

#include "common/macros.h"
#include <memory>
#include <string_view>

#include "mob_controller.h"

class CCharEntity;
class CTrustEntity;

namespace gambits
{

class CGambitsContainer;

}

class CTrustController : public CMobController
{
public:
    CTrustController(CCharEntity*, CTrustEntity*);
    ~CTrustController() override;

    DISALLOW_COPY_AND_MOVE(CTrustController);

    auto Tick(timer::time_point) -> Task<void> override;
    void Despawn() override;
    auto Ability(EntityId target, uint16 abilityid) -> bool override;
    auto Cast(EntityId target, SpellID spellid) -> bool override;
    auto RangedAttack(EntityId target) -> bool override;
    void Reset() override;

    // Commands are accepted only for the summoner's supported, live trusts.
    auto Order(CCharEntity* PMaster, std::string_view action, CBattleEntity* PTarget) -> bool;
    void RecordOrderAction(const action_t& action);

    static constexpr float RoamDistance    = { 3.0f };
    static constexpr float SpawnDistance   = { 3.0f };
    static constexpr float CastingDistance = { 15.0f };
    static constexpr float WarpDistance    = { 30.0f };

    auto GetTopEnmity() const -> CBattleEntity*;
    auto GetCombatTarget() const -> CBattleEntity*;
    auto GetPartyPosition() const -> uint8;

    std::unique_ptr<gambits::CGambitsContainer> m_GambitsContainer;

protected:
    auto DoCombatTick(timer::time_point tick) -> Task<void> override;
    auto DoRoamTick(timer::time_point tick) -> Task<void> override;

private:
    enum class OrderState : uint8
    {
        None,
        Stop,
        Attack,
        PullMelee,
        PullAbility,
        PullSpell,
        Returning,
    };

    auto ValidOrderOwner(CCharEntity* PMaster) const -> bool;
    auto ValidOrderTarget(CMobEntity* PTarget) const -> bool;
    auto HasPullEnmity(CMobEntity* PTarget) const -> bool;
    auto TickOrder(timer::time_point tick) -> Task<void>;
    void StopOrder();
    void MoveOrder(const CBattleEntity* PTarget, float range);

    OrderState        m_Order        = OrderState::None;
    OrderState        m_OrderCommand = OrderState::None;
    EntityId          m_OrderTarget;
    uint64            m_OrderTargetGeneration = 0;
    timer::time_point m_OrderCommandTime{};
    timer::time_point m_OrderDeadline{};
    timer::time_point m_OrderRetryTime{};
    timer::time_point m_OrderPathTime{};
    uint8             m_OrderAttempts       = 0;
    bool              m_OrderActionFinished = false;
    bool              m_OrderMasterEngaged  = false;

    auto DoNonCombatTick(timer::time_point tick) -> Task<void>;
    void Declump(const CCharEntity* PMaster, const CBattleEntity* PTarget) const;
    void PathOutToDistance(const CBattleEntity* PTarget, float amount);
    void PositionOnFlank(CBattleEntity* PTarget);

    EntityId          m_FlankTarget;
    bool              m_FlankSettled     = false;
    uint8             m_FlankFacing      = 0;
    uint8             m_FlankProbeOffset = 0;
    timer::time_point m_FlankTurnTime{};
    timer::time_point m_LastFlankPlanTime{};
    bool              m_UrgentPositionEpisode = false;
    timer::time_point m_UrgentPositionUntil{};

    timer::time_point m_LastRepositionTime;
    uint8             m_failedRepositionAttempts;
    bool              m_InTransit;

    timer::time_point                 m_CombatEndTime;
    timer::time_point                 m_LastHealTickTime;
    std::vector<std::chrono::seconds> m_tickDelays      = { 15s, 10s, 10s, 3s };
    std::size_t                       m_NumHealingTicks = { 0 };

    timer::time_point m_LastRangedAttackTime;
};
