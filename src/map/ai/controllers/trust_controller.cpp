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

#include "trust_controller.h"

#include "ability.h"
#include "action/action.h"
#include "ai/helpers/gambits_container.h"
#include "ai/helpers/targetfind.h"
#include "ai/helpers/trust_positioning.h"
#include "ai/states/magic_state.h"
#include "ai/states/range_state.h"
#include "data/enums/mob_mod.h"
#include "enmity_container.h"
#include "entities/char_entity.h"
#include "entities/trust_entity.h"
#include "items/item_weapon.h"
#include "mob_spell_list.h"
#include "player_controller.h"
#include "recast_container.h"
#include "status_effect_container.h"
#include "utils/charutils.h"
#include "zone.h"

#include "common/settings.h"

#include <algorithm>

namespace
{

auto hasSpellAtCurrentLevel(const CTrustEntity& trust, SpellID id) -> bool
{
    if (!trust.m_SpellListContainer)
    {
        return false;
    }

    return std::ranges::any_of(trust.m_SpellListContainer->m_spellList, [id, level = trust.GetMLevel()](const MobSpell_t& spell)
                               {
                                   return spell.spellId == id && level >= spell.min_level && level <= spell.max_level;
                               });
}

enum TRUST_MOVEMENT_TYPE : int8
{
    // NOTE: If you need to add special movement types, add descending into the minus values.
    //     : All of the positive values are taken for the ranged movement range.
    // NOTE: You can use any positive value as a distance, and it will act as MID_RANGE or LONG_RANGE, but with the value you've provided.
    //     : For example:
    //     :     mob:setMobMod(xi.mobMod.TRUST_DISTANCE, 20)
    //     : Will set the combat distance the trust tries to stick to to 20'
    // NOTE: If a Trust doesn't immediately sprint to a certain distance at the start of battle, it's probably NO_MOVE or MELEE.
    NO_MOVE    = -1, // Will stand still providing they're within casting distance of their master and target when the fight starts. Otherwise will reposition to be within 9.0' of both
    NON_COMBAT = -2, // Will follow the master if first trust in party and will follow the trust in front if lower in the list.
    FLANK      = -3, // Server-configured healer positioning relative to the enemy's facing.
    MELEE      = 0,  // Default: will continually reposition to stay within melee range of the target
    MID_RANGE  = 6,  // Will path at the start of battle to 6' away from the target, and try to stay at that distance
    LONG_RANGE = 12, // Will path at the start of battle to 12' away from the target, and try to stay at that distance
};

} // namespace

CTrustController::CTrustController(CCharEntity* PChar, CTrustEntity* PTrust)
: CMobController(PTrust)
, m_GambitsContainer(std::make_unique<gambits::CGambitsContainer>(PTrust))
, m_failedRepositionAttempts(0)
, m_InTransit(false)
{
}

CTrustController::~CTrustController()
{
    if (POwner->PAI)
    {
        if (POwner->PAI->IsEngaged())
        {
            POwner->PAI->Internal_Disengage();
        }
        POwner->PAI->PathFind.reset();
    }

    POwner->allegiance = xi::Allegiance::Player;
    POwner->status     = xi::Status::Disappear;
}

void CTrustController::Reset()
{
    CMobController::Reset();
    m_Order        = OrderState::None;
    m_OrderCommand = OrderState::None;
    m_OrderTarget.clean();
    m_OrderAttempts       = 0;
    m_OrderActionFinished = false;
    m_InTransit           = false;
    m_FlankTarget.clean();
    m_FlankSettled          = false;
    m_FlankProbeOffset      = 0;
    m_UrgentPositionEpisode = false;
}

auto CTrustController::ValidOrderOwner(CCharEntity* PMaster) const -> bool
{
    const auto* PTrust = static_cast<CTrustEntity*>(POwner);
    return PMaster && PTrust->PMaster == PMaster && !PMaster->isDead() && !PMaster->isCharmed &&
           !PTrust->isDead() && !PTrust->isCharmed && !PTrust->released() &&
           PTrust->status == xi::Status::Normal && PMaster->status == xi::Status::Normal &&
           PTrust->loc.zone == PMaster->loc.zone && PTrust->PInstance == PMaster->PInstance &&
           (PTrust->trustID() == static_cast<uint32>(SpellID::Valaineral) || PTrust->trustID() == static_cast<uint32>(SpellID::Kupipi)) &&
           std::find(PMaster->PTrusts.begin(), PMaster->PTrusts.end(), PTrust) != PMaster->PTrusts.end();
}

auto CTrustController::ValidOrderTarget(CMobEntity* PTarget) const -> bool
{
    auto* PMaster = dynamic_cast<CCharEntity*>(POwner->PMaster);
    return ValidOrderOwner(PMaster) && PTarget && PTarget->objtype == TYPE_MOB && !PTarget->PMaster &&
           !PTarget->isDead() && (PTarget->status == xi::Status::Normal || PTarget->status == xi::Status::Update) && !PTarget->isCharmed &&
           PTarget->loc.zone == POwner->loc.zone && PTarget->PInstance == POwner->PInstance &&
           PMaster->PAI->TargetFind->getValidTarget(PTarget, xi::TargetType::Enemy) == PTarget &&
           POwner->PAI->TargetFind->getValidTarget(PTarget, xi::TargetType::Enemy) == PTarget &&
           !PTarget->GetUntargetable() && PMaster->IsMobOwner(PTarget) &&
           distance(PMaster->loc.p, PTarget->loc.p) <= WarpDistance &&
           distance(PMaster->loc.p, POwner->loc.p) <= WarpDistance &&
           distance(POwner->loc.p, PTarget->loc.p) <= WarpDistance + CastingDistance &&
           PMaster->CanSeeTarget(PTarget) && POwner->CanSeeTarget(PTarget);
}

auto CTrustController::HasPullEnmity(CMobEntity* PTarget) const -> bool
{
    const auto* enmity = PTarget->PEnmityContainer->GetEnmityList();
    const auto  entry  = enmity->find(POwner->id);
    return entry != enmity->end() && entry->second.active && entry->second.CE + entry->second.VE > 0;
}

void CTrustController::RecordOrderAction(const action_t& action)
{
    const bool matchingAction = (m_Order == OrderState::PullMelee && action.actiontype == ActionCategory::BasicAttack) ||
                                (m_Order == OrderState::PullAbility && action.actiontype == ActionCategory::AbilityFinish) ||
                                (m_Order == OrderState::PullSpell && action.actiontype == ActionCategory::MagicFinish);
    if (!matchingAction)
    {
        return;
    }

    for (const auto& target : action.targets)
    {
        if (target.actorId == m_OrderTarget.UniqueNo && !target.results.empty())
        {
            m_OrderActionFinished = true;
            return;
        }
    }
}

void CTrustController::StopOrder()
{
    // State cleanup retires executing states safely and preserves unrelated script timers.
    // Trust gambits dispatch directly, so there is no queued combat command to discard.
    if (!POwner->isDead() && POwner->status == xi::Status::Normal)
    {
        POwner->PAI->ClearStateStack();
    }
    POwner->PAI->Internal_Disengage();
    POwner->PAI->PathFind->Clear();
    Reset();
    m_Order              = OrderState::Stop;
    m_OrderCommand       = OrderState::Stop;
    m_OrderMasterEngaged = POwner->PMaster && POwner->PMaster->PAI->IsEngaged();
    m_CombatEndTime      = timer::now();
}

auto CTrustController::Order(CCharEntity* PMaster, std::string_view action, CBattleEntity* PTarget) -> bool
{
    if (!settings::get<bool>("main.ENABLE_SMART_TRUSTS") || !ValidOrderOwner(PMaster))
    {
        return false;
    }

    if (action == "stop")
    {
        if (m_Order != OrderState::Stop)
        {
            StopOrder();
            m_OrderCommandTime = timer::now();
        }
        return true;
    }

    auto* trust = static_cast<CTrustEntity*>(POwner);
    auto  order = OrderState::None;
    if (action == "attack")
    {
        order = OrderState::Attack;
    }
    else if (action == "pull-melee")
    {
        order = OrderState::PullMelee;
    }
    else if (action == "pull-ability" && trust->trustID() == static_cast<uint32>(SpellID::Valaineral) &&
             trust->canUseRegisteredAbility(ABILITY_PROVOKE))
    {
        order = OrderState::PullAbility;
    }
    else if (action == "pull-spell" && trust->trustID() == static_cast<uint32>(SpellID::Kupipi) &&
             hasSpellAtCurrentLevel(*trust, SpellID::Slow))
    {
        order = OrderState::PullSpell;
    }

    auto* PMob = dynamic_cast<CMobEntity*>(PTarget);
    if (order == OrderState::None || !ValidOrderTarget(PMob))
    {
        return false;
    }

    if (m_OrderCommand == order && m_OrderTarget == PMob && m_OrderTargetGeneration == PMob->spawnGeneration())
    {
        return true;
    }

    if (timer::now() < m_OrderCommandTime + 1s ||
        (order != OrderState::Attack && (!POwner->PAI->CanChangeState() || HasPullEnmity(PMob))))
    {
        return false;
    }

    if ((order == OrderState::PullAbility && POwner->PRecastContainer->HasRecast(xi::RecastType::Ability, static_cast<xi::Recast>(ABILITY_PROVOKE), 0s)) ||
        (order == OrderState::PullSpell && POwner->PRecastContainer->Has(xi::RecastType::Magic, static_cast<xi::Recast>(SpellID::Slow))))
    {
        return false;
    }

    // A group attack can arrive during a cure. Finish the current action
    // before switching targets, while stop still interrupts immediately.
    if (POwner->PAI->CanChangeState())
    {
        StopOrder();
    }
    m_Order                 = order;
    m_OrderCommand          = order;
    m_OrderTarget           = PMob->entityId();
    m_OrderTargetGeneration = PMob->spawnGeneration();
    m_OrderCommandTime      = timer::now();
    m_OrderDeadline         = timer::now() + 30s;
    m_OrderRetryTime        = timer::time_point{};
    m_OrderPathTime         = timer::time_point{};
    return true;
}

void CTrustController::MoveOrder(const CBattleEntity* PTarget, const float range)
{
    if (!POwner->PAI->CanFollowPath() || POwner->GetSpeed() == 0 || POwner->StatusEffectContainer->HasPreventActionEffect(true))
    {
        return;
    }

    if (distance(POwner->loc.p, PTarget->loc.p) <= range)
    {
        POwner->PAI->PathFind->Clear();
        return;
    }

    if (m_Tick >= m_OrderPathTime)
    {
        // Use the navmesh route, never StepTo or WarpTo, while fetching a mob.
        POwner->PAI->PathFind->PathTo(PTarget->loc.p, PATHFLAG_RUN);
        m_OrderPathTime = m_Tick + 1s;
    }
    POwner->PAI->PathFind->FollowPath(m_Tick);
}

auto CTrustController::TickOrder(const timer::time_point tick) -> Task<void>
{
    auto* PMaster = dynamic_cast<CCharEntity*>(POwner->PMaster);
    if (!ValidOrderOwner(PMaster))
    {
        StopOrder();
        co_return;
    }

    if (m_Order == OrderState::Stop)
    {
        if (!POwner->PAI->CanFollowPath() || POwner->GetSpeed() == 0 || POwner->StatusEffectContainer->HasPreventActionEffect(true))
        {
            co_return;
        }

        // A target switch while engaged is not a new engagement cycle.
        const bool engaged = PMaster->PAI->IsEngaged();
        if (engaged && !m_OrderMasterEngaged)
        {
            m_Order = OrderState::None;
        }
        m_OrderMasterEngaged = engaged;
        co_await DoRoamTick(tick);
        co_return;
    }

    auto* PTarget = m_OrderTarget.resolve<CMobEntity>();
    if (!ValidOrderTarget(PTarget) || PTarget->spawnGeneration() != m_OrderTargetGeneration)
    {
        StopOrder();
        co_return;
    }

    if (m_Order != OrderState::Attack && tick >= m_OrderDeadline)
    {
        StopOrder();
        co_return;
    }

    if (POwner->StatusEffectContainer->HasPreventActionEffect(true))
    {
        co_return;
    }

    if (m_Order == OrderState::Attack)
    {
        if (!POwner->PAI->CanChangeState())
        {
            co_return;
        }

        if (!POwner->PAI->IsEngaged())
        {
            POwner->PAI->Internal_Engage(m_OrderTarget);
        }
        else if (POwner->battleTarget() != m_OrderTarget)
        {
            POwner->PAI->Internal_ChangeTarget(m_OrderTarget);
        }
        if (POwner->PAI->IsEngaged() && POwner->battleTarget() == m_OrderTarget)
        {
            co_await DoCombatTick(tick);
        }
        co_return;
    }

    if (m_Order == OrderState::Returning)
    {
        MoveOrder(PMaster, RoamDistance);
        if (distance(POwner->loc.p, PMaster->loc.p) <= RoamDistance)
        {
            m_Order = OrderState::Attack;
            POwner->PAI->Internal_Engage(m_OrderTarget);
        }
        co_return;
    }

    if (m_OrderActionFinished && HasPullEnmity(PTarget))
    {
        const auto target     = m_OrderTarget;
        const auto command    = m_OrderCommand;
        const auto generation = m_OrderTargetGeneration;
        StopOrder();
        m_Order                 = OrderState::Returning;
        m_OrderCommand          = command;
        m_OrderTarget           = target;
        m_OrderTargetGeneration = generation;
        m_OrderDeadline         = tick + 20s;
        m_OrderPathTime         = timer::time_point{};
        co_return;
    }

    if (m_Order == OrderState::PullMelee)
    {
        if (!POwner->PAI->IsEngaged())
        {
            POwner->PAI->Internal_Engage(m_OrderTarget);
        }
        MoveOrder(PTarget, POwner->GetMeleeRange(PTarget));
        co_return;
    }

    if (!POwner->PAI->CanChangeState())
    {
        co_return;
    }

    const auto actionRange = [&]() -> float
    {
        if (m_Order == OrderState::PullAbility)
        {
            return ability::GetAbility(ABILITY_PROVOKE)->getRange();
        }
        return CastingDistance;
    }();

    MoveOrder(PTarget, actionRange);
    if (distance(POwner->loc.p, PTarget->loc.p) > actionRange || tick < m_OrderRetryTime)
    {
        co_return;
    }

    if (m_OrderAttempts >= 3)
    {
        StopOrder();
        co_return;
    }

    ++m_OrderAttempts;
    m_OrderRetryTime = tick + 3s;
    if (m_Order == OrderState::PullAbility)
    {
        Ability(m_OrderTarget, ABILITY_PROVOKE);
    }
    else
    {
        Cast(m_OrderTarget, SpellID::Slow);
    }
    co_return;
}

void CTrustController::Despawn()
{
    POwner->PMaster   = nullptr;
    POwner->animation = xi::Animation::Despawn;
    CMobController::Despawn();
}

auto CTrustController::Tick(timer::time_point tick) -> Task<void>
{
    TracyZoneScoped;
    TracyZoneString(POwner->getName());

    m_Tick = tick;

    auto* PTrust = static_cast<CTrustEntity*>(POwner);

    if (!PTrust->PMaster)
    {
        co_return;
    }

    if (PTrust->PMaster->isCharmed)
    {
        this->Despawn();
        co_return;
    }

    if (m_Order != OrderState::None)
    {
        if (!settings::get<bool>("main.ENABLE_SMART_TRUSTS"))
        {
            StopOrder();
            m_Order = OrderState::None;
        }
        else
        {
            co_await TickOrder(tick);
            co_return;
        }
    }

    const bool nonCombatFollowTrust = PTrust->getMobMod(xi::MobMod::TrustDistance) == TRUST_MOVEMENT_TYPE::NON_COMBAT;

    if (PTrust->PMaster->PAI->IsEngaged() && nonCombatFollowTrust)
    {
        co_await DoNonCombatTick(tick);
    }
    else if (POwner->PAI->IsEngaged())
    {
        co_await DoCombatTick(tick);
    }
    else if (!POwner->isDead())
    {
        co_await DoRoamTick(tick);
    }

    co_return;
}

auto CTrustController::DoCombatTick(timer::time_point tick) -> Task<void>
{
    TracyZoneScoped;

    CTrustEntity* PTrust  = static_cast<CTrustEntity*>(POwner);
    CCharEntity*  PMaster = static_cast<CCharEntity*>(POwner->PMaster);
    CMobEntity*   PMob    = dynamic_cast<CMobEntity*>(PMaster->GetBattleTarget());
    setTarget(POwner->GetBattleTarget());
    auto* PTarget = target().resolve<CBattleEntity>();

    if (m_Order == OrderState::None && !PMaster->PAI->IsEngaged())
    {
        PTrust->PAI->Internal_Disengage();
        m_CombatEndTime = m_Tick;
    }

    if (m_Order == OrderState::None && PMaster && PMob && PTrust->battleTarget() != PMaster->battleTarget())
    {
        auto  masterID   = PMaster->id;
        auto* enmityList = PMob->PEnmityContainer->GetEnmityList();
        bool  hasEnmity  = false;

        if (auto it = enmityList->find(masterID); it != enmityList->end())
        {
            const EnmityObject_t& entry = it->second;
            // Only treat as "has enmity" if:
            // the entry is active,
            // the CE+VE is positive,
            // and the master is within enmity range (same checks used when adding enmity).
            if (entry.active && (entry.CE + entry.VE) > 0)
            {
                hasEnmity = true;
            }
        }

        if (hasEnmity)
        {
            PTrust->PAI->Internal_ChangeTarget(PMaster->battleTarget());
        }
    }

    // If busy, don't run around!
    if (PTrust->PAI->IsCurrentState<CMagicState>() || PTrust->PAI->IsCurrentState<CRangeState>())
    {
        co_return;
    }

    if (PTarget)
    {
        if (PTrust->PAI->CanFollowPath() && PTrust->GetSpeed() > 0)
        {
            float currentDistanceToTarget = distance(PTrust->loc.p, PTarget->loc.p);
            float currentDistanceToMaster = distance(PTrust->loc.p, PMaster->loc.p);

            if (m_Order == OrderState::None && !PMaster->PAI->IsEngaged() && currentDistanceToTarget > WarpDistance)
            {
                PTrust->PAI->PathFind->WarpTo(PTarget->loc.p);
            }

            PTrust->PAI->PathFind->LookAt(PTarget->loc.p);

            const auto nativeMovement   = PTrust->getMobMod(xi::MobMod::TrustDistance);
            const auto movementDistance = [&]() -> int16
            {
                if (nativeMovement == TRUST_MOVEMENT_TYPE::NO_MOVE)
                {
                    return 9;
                }
                return nativeMovement;
            }();
            const auto leash = [&]
            {
                if (nativeMovement == TRUST_MOVEMENT_TYPE::NO_MOVE)
                {
                    return CastingDistance;
                }
                return static_cast<float>(PTrust->GetLocalVar("StPosLeash"));
            }();
            const bool canReposition = trust::positioning::leashAllowsMovement(currentDistanceToMaster, currentDistanceToTarget, leash);
            if (canReposition)
            {
                switch (movementDistance)
                {
                    case TRUST_MOVEMENT_TYPE::FLANK:
                    {
                        PositionOnFlank(PTarget);
                        break;
                    }
                    case TRUST_MOVEMENT_TYPE::NON_COMBAT:
                    {
                        // Non-combat followers should not use target-distance positioning.
                        break;
                    }
                    case TRUST_MOVEMENT_TYPE::MELEE:
                    {
                        std::unique_ptr<CBasicPacket> err;
                        if (!PTrust->CanAttack(PTarget, err) && PTrust->GetSpeed() > 0)
                        {
                            if (currentDistanceToTarget > RoamDistance)
                            {
                                if (currentDistanceToTarget < RoamDistance * 3.0f &&
                                    PTrust->PAI->PathFind->PathAround(PTarget->loc.p, RoamDistance, PATHFLAG_RUN))
                                {
                                    PTrust->PAI->PathFind->FollowPath(m_Tick);
                                }
                                else if (PTrust->GetSpeed() > 0)
                                {
                                    PTrust->PAI->PathFind->StepTo(PTarget->loc.p, true);
                                }
                            }
                        }
                        break;
                    }
                    case TRUST_MOVEMENT_TYPE::MID_RANGE:
                        [[fallthrough]];
                    case TRUST_MOVEMENT_TYPE::LONG_RANGE:
                        [[fallthrough]];
                    default: // Using the positive-non-zero movementDistance mobMod value
                    {
                        PathOutToDistance(PTarget, static_cast<float>(movementDistance));
                        break;
                    }
                }
            }

            if (movementDistance != TRUST_MOVEMENT_TYPE::FLANK && !PTrust->PAI->PathFind->IsFollowingPath())
            {
                Declump(PMaster, PTarget);
            }
        }

        if (!m_InTransit)
        {
            PTrust->PAI->PathFind->FollowPath(m_Tick);
        }

        co_await m_GambitsContainer->Tick(tick);

        PTrust->PAI->EventHandler.triggerListener("COMBAT_TICK", PTrust, PMaster, PTarget);
    }

    co_return;
}

auto CTrustController::DoNonCombatTick(const timer::time_point tick) -> Task<void>
{
    TracyZoneScoped;

    auto* PTrust  = static_cast<CTrustEntity*>(POwner);
    auto* PMaster = static_cast<CCharEntity*>(POwner->PMaster);

    if (!PMaster)
    {
        co_return;
    }

    // Keep COMBAT_TICK target valid for listeners/gambits.
    setTarget(PMaster->GetBattleTarget());
    auto* PTarget = target().resolve<CBattleEntity>();

    // Non-combat trust follow order:
    // - first trust follows master
    // - others follow the trust directly in front of them
    uint8 currentPartyPos = GetPartyPosition();

    CBattleEntity* PFollowTarget = PMaster;
    if (currentPartyPos > 0 && static_cast<size_t>(currentPartyPos - 1) < PMaster->PTrusts.size())
    {
        if (auto* PLeadTrust = PMaster->PTrusts.at(currentPartyPos - 1); PLeadTrust && PLeadTrust != PTrust)
        {
            PFollowTarget = PLeadTrust;
        }
    }

    // First trust keeps a bit more space from master.
    constexpr float FirstTrustFollowDistance = 3.0f; // tune as needed
    const float     desiredFollowDistance    = (currentPartyPos == 0) ? FirstTrustFollowDistance : RoamDistance;

    float currentDistance = distance(PTrust->loc.p, PFollowTarget->loc.p);

    // Simple declump so non-combat trusts don't stack on each other.
    for (auto* POtherTrust : PMaster->PTrusts)
    {
        if (POtherTrust != PTrust &&
            distance(POtherTrust->loc.p, PTrust->loc.p) < 1.0f &&
            !PTrust->PAI->PathFind->IsFollowingPath())
        {
            // Sidestep the trust we are stacked on, with odd/even party slots taking opposite sides.
            const float amount  = (currentPartyPos % 2) ? 1.0f : -1.0f;
            const auto  new_pos = sidestepPosition(PTrust->loc.p, POtherTrust->loc.p, amount);

            if (PTrust->PAI->PathFind->ValidPosition(new_pos) &&
                PTrust->PAI->PathFind->PathTo(new_pos, PATHFLAG_RUN))
            {
                PTrust->PAI->PathFind->FollowPath(m_Tick);
            }
            break;
        }
    }

    if (currentDistance > WarpDistance)
    {
        PTrust->PAI->PathFind->WarpTo(PFollowTarget->loc.p);
    }
    else if (currentDistance > desiredFollowDistance)
    {
        if (currentDistance < desiredFollowDistance * 3.0f &&
            PTrust->PAI->PathFind->PathAround(PFollowTarget->loc.p, desiredFollowDistance, PATHFLAG_RUN))
        {
            PTrust->PAI->PathFind->FollowPath(m_Tick);
        }
        else if (PTrust->GetSpeed() > 0)
        {
            PTrust->PAI->PathFind->StepTo(PFollowTarget->loc.p, true);
        }
    }

    if (PTrust->PAI->PathFind->IsFollowingPath())
    {
        PTrust->PAI->PathFind->FollowPath(m_Tick);
    }

    // Keep gambits active in combat, but only while stationary.
    if (PMaster->PAI->IsEngaged() && !PTrust->PAI->PathFind->IsFollowingPath())
    {
        co_await m_GambitsContainer->Tick(tick);
        PTrust->PAI->EventHandler.triggerListener("COMBAT_TICK", PTrust, PMaster, PTarget);
    }

    co_return;
}

auto CTrustController::DoRoamTick(timer::time_point tick) -> Task<void>
{
    TracyZoneScoped;

    auto*      PMaster              = static_cast<CCharEntity*>(POwner->PMaster);
    const auto masterLastAttackTime = static_cast<CPlayerController*>(PMaster->PAI->GetController())->getLastAttackTime();
    const bool masterMeleeSwing     = masterLastAttackTime > timer::now() - 1s;

    bool trustEngageCondition = false;
    // NOTE: charvars are now cached, this is essentially a localvar read now.
    switch (charutils::GetCharVar(PMaster, "TrustEngageType"))
    {
        case 1: // Master engages a monster, no melee swing required
        {
            trustEngageCondition = PMaster->GetBattleTarget();
            break;
        }
        case 0: // Nothing set
            [[fallthrough]];
        default: // Something invalid set
        {
            // Default retail behavior: Master engages a monster and executes a melee swing
            trustEngageCondition = PMaster->GetBattleTarget() && masterMeleeSwing;
            break;
        }
    }

    constexpr uint16 modelID_Cornelia = 3119; // Cornielia does not have an Attack Schedule so do not engage.

    if (m_Order == OrderState::None && PMaster->PAI->IsEngaged() && trustEngageCondition && POwner->GetModelId() != modelID_Cornelia)
    {
        POwner->PAI->Internal_Engage(PMaster->battleTarget());
    }

    const uint8 currentPartyPos = GetPartyPosition();
    const auto* PFollowTarget   = [&]() -> const CBattleEntity*
    {
        if (m_Order == OrderState::Stop || currentPartyPos == 0)
        {
            return PMaster;
        }
        return PMaster->PTrusts.at(currentPartyPos - 1);
    }();
    const float currentDistance = distance(POwner->loc.p, PFollowTarget->loc.p);

    // Formation following thresholds (in yalms)
    // First trust follows master more closely than other trusts follow each other
    const bool isFirstTrust = (currentPartyPos == 0);

    const float declumpDistance = isFirstTrust ? 1.0f : 1.5f; // Too close, need to move away
    const float followMax       = isFirstTrust ? 2.0f : 3.5f; // Maximum follow distance before moving closer
    const float followTarget    = isFirstTrust ? 1.5f : 3.0f; // Ideal follow distance

    // Handle formation movement based on distance thresholds
    if (currentDistance < declumpDistance)
    {
        // Too close to follow target - push away to maintain formation spacing
        position_t awayFromTarget = PFollowTarget->loc.p;
        awayFromTarget.rotation   = worldAngle(PFollowTarget->loc.p, POwner->loc.p);
        const auto spacedPos      = nearPosition(awayFromTarget, followTarget + 0.5f, 0.0f);

        if (POwner->PAI->PathFind->ValidPosition(spacedPos) &&
            POwner->PAI->PathFind->PathTo(spacedPos, PATHFLAG_RUN))
        {
            POwner->PAI->PathFind->FollowPath(m_Tick);
        }
    }
    else if (currentDistance > followMax)
    {
        // Too far from follow target - move closer to maintain formation
        if (currentDistance > WarpDistance)
        {
            // Warp if extremely too far
            POwner->PAI->PathFind->WarpTo(PFollowTarget->loc.p);
        }
        else
        {
            // Path or step closer to follow target
            if (currentDistance < RoamDistance * 3.0f && POwner->PAI->PathFind->PathAround(PFollowTarget->loc.p, followTarget, PATHFLAG_RUN))
            {
                POwner->PAI->PathFind->FollowPath(m_Tick);
            }
            else if (POwner->GetSpeed() > 0)
            {
                POwner->PAI->PathFind->StepTo(PFollowTarget->loc.p, true);
            }
        }
    }
    else
    {
        // In formation range - stop pathfinding to prevent circling
        if (POwner->PAI->PathFind->IsFollowingPath())
        {
            POwner->PAI->PathFind->Clear();
        }
    }

    if (POwner->CanRest() && m_Tick - POwner->LastAttacked > m_tickDelays.at(0) && m_Tick - m_CombatEndTime > m_tickDelays.at(0) &&
        m_Tick - m_LastHealTickTime > m_tickDelays.at(m_NumHealingTicks))
    {
        if (POwner->health.hp != POwner->health.maxhp || POwner->health.mp != POwner->health.maxmp)
        {
            // recover 5% HP & MP
            const uint32 recoverHP = static_cast<uint32>(POwner->health.maxhp * 0.05);
            const uint32 recoverMP = static_cast<uint32>(POwner->health.maxmp * 0.05);
            POwner->addHP(recoverHP);
            POwner->addMP(recoverMP);
            m_LastHealTickTime = m_Tick;
            POwner->updatemask |= UPDATE_HP;
            m_NumHealingTicks = std::clamp(m_NumHealingTicks + 1, static_cast<std::size_t>(0U), m_tickDelays.size() - 1U);
        }
    }

    co_return;
}

void CTrustController::Declump(const CCharEntity* PMaster, const CBattleEntity* PTarget) const
{
    TracyZoneScoped;

    const uint8 currentPartyPos = GetPartyPosition();
    for (const auto* POtherTrust : PMaster->PTrusts)
    {
        if (POtherTrust == POwner || POtherTrust->PAI->PathFind->IsFollowingPath() || distance(POtherTrust->loc.p, POwner->loc.p) >= 1.5f)
        {
            continue;
        }

        // Sidestep relative to the shared target so trusts spread around the enemy rather than away from each other.
        const float moveAmount = xirand::GetRandomNumber(0.0f, 1.5f) * ((currentPartyPos % 2) ? 1.0f : -1.0f);
        const auto  newPos     = sidestepPosition(POwner->loc.p, PTarget->loc.p, moveAmount);

        if (POwner->PAI->PathFind->ValidPosition(newPos))
        {
            POwner->PAI->PathFind->PathTo(newPos, PATHFLAG_RUN);
        }
        break;
    }
}

void CTrustController::PositionOnFlank(CBattleEntity* PTarget)
{
    auto*       PMaster = static_cast<CCharEntity*>(POwner->PMaster);
    auto&       path    = *POwner->PAI->PathFind;
    const auto* PTank   = GetTopEnmity();
    const auto  spread  = POwner->GetLocalVar("StPosSpread");
    const auto  side    = POwner->GetLocalVar("StPosSide");
    const auto  desired = static_cast<float>(std::min(POwner->GetLocalVar("StPosRange"), 25U));
    const auto  buffer  = [&]
    {
        const auto configured = POwner->GetLocalVar("StPosBuffer");
        if (configured >= 1 && configured <= 3)
        {
            return static_cast<float>(configured);
        }
        return 2.0f;
    }();
    const float coverageRange = CastingDistance - buffer;

    std::vector<CBattleEntity*> allies;
    PMaster->ForPartyWithTrusts([&](CBattleEntity* PMember)
                                {
                                    if (PMember != POwner && PMember->isAlive() && PMember->loc.zone == POwner->loc.zone && PMember->PInstance == POwner->PInstance && allies.size() < 5)
                                    {
                                        allies.push_back(PMember);
                                    }
                                });

    const auto coverageAt = [&](const position_t& position, float range)
    {
        trust::positioning::Coverage coverage;
        for (const auto* PAlly : allies)
        {
            if (distance(position, PAlly->loc.p) <= range)
            {
                ++coverage.allies;
                if (PAlly->GetHPP() < 25)
                {
                    ++coverage.urgent;
                }
                if (PAlly == PTank)
                {
                    ++coverage.tank;
                }
            }
        }
        return coverage;
    };

    const auto currentCoverage = coverageAt(POwner->loc.p, coverageRange);
    const auto actionCoverage  = coverageAt(POwner->loc.p, CastingDistance);
    m_InTransit                = false;

    // Allow a full native gambit cycle even when no usable cure is available.
    const bool urgent = actionCoverage.urgent > 0 || POwner->GetHPP() < 25;
    if (urgent && !m_UrgentPositionEpisode)
    {
        m_UrgentPositionEpisode = true;
        m_UrgentPositionUntil   = m_Tick + 3s;
        m_LastRepositionTime    = m_Tick;
    }
    else if (!urgent)
    {
        m_UrgentPositionEpisode = false;
    }

    const bool hasAggro = PTank == POwner;
    if ((urgent && m_Tick < m_UrgentPositionUntil) || (hasAggro && actionCoverage.allies > 0))
    {
        path.Clear();
        return;
    }

    const auto preservesUrgent = [&](const position_t& position)
    {
        for (const auto* PAlly : allies)
        {
            if (PAlly->GetHPP() < 25 && distance(POwner->loc.p, PAlly->loc.p) <= CastingDistance &&
                distance(position, PAlly->loc.p) > CastingDistance)
            {
                return false;
            }
        }
        return true;
    };

    if (m_FlankTarget != PTarget->entityId())
    {
        path.Clear();
        m_FlankTarget      = PTarget->entityId();
        m_FlankSettled     = false;
        m_FlankFacing      = PTarget->loc.p.rotation;
        m_FlankTurnTime    = m_Tick;
        m_FlankProbeOffset = 0;
    }

    if (path.IsFollowingPath())
    {
        if (!preservesUrgent(path.GetDestination()) || distance(POwner->loc.p, path.GetDestination()) <= 1.0f)
        {
            path.Clear();
            m_LastRepositionTime = m_Tick;
        }
        return;
    }

    if (m_Tick - m_LastRepositionTime < 3s)
    {
        return;
    }
    m_LastRepositionTime = m_Tick;
    if (std::abs(angleDifference(PTarget->loc.p.rotation, m_FlankFacing)) > 8)
    {
        m_FlankFacing   = PTarget->loc.p.rotation;
        m_FlankTurnTime = m_Tick;
    }

    const float currentRange = distance(POwner->loc.p, PTarget->loc.p);
    const bool  rangeFits    = desired == 0 || std::abs(currentRange - desired) <= 2.5f;
    const bool  sideFits     = (side == 0 && beside(POwner->loc.p, PTarget->loc.p, 64)) ||
                               (side == 1 && toEntitysLeft(POwner->loc.p, PTarget->loc.p, 64)) ||
                               (side == 2 && toEntitysRight(POwner->loc.p, PTarget->loc.p, 64));
    if (m_FlankSettled && sideFits && rangeFits && currentCoverage.allies == allies.size() && path.ValidPosition(POwner->loc.p))
    {
        // All allies are covered. Only far mode needs occasional probes for extra distance.
        if (desired > 0 || m_Tick - m_LastFlankPlanTime < 10s)
        {
            return;
        }
    }
    m_LastFlankPlanTime = m_Tick;

    struct Candidate
    {
        position_t                   position;
        trust::positioning::Coverage coverage;
        bool                         preferredSide;
        float                        rangeError;
        float                        travel;
    };

    const auto makeCandidate = [&](const position_t& position, bool preferredSide)
    {
        const float enemyDistance = distance(position, PTarget->loc.p);
        const float rangeError    = [&]
        {
            if (desired > 0)
            {
                return std::abs(enemyDistance - desired);
            }
            return -enemyDistance;
        }();
        return Candidate{ position, coverageAt(position, coverageRange), preferredSide, rangeError, distance(POwner->loc.p, position) };
    };
    const auto better = [spread](const Candidate& left, const Candidate& right)
    {
        const auto comparison = trust::positioning::compareCoverage(left.coverage, right.coverage, spread);
        if (comparison != 0)
        {
            return comparison > 0;
        }
        if (left.preferredSide != right.preferredSide)
        {
            return left.preferredSide;
        }
        if (std::floor(left.rangeError) != std::floor(right.rangeError))
        {
            return std::floor(left.rangeError) < std::floor(right.rangeError);
        }
        return left.travel < right.travel;
    };

    // Snap height through the same navmesh used by PathTo, rejecting large projections.
    const auto validate = [&](position_t& position)
    {
        const auto snapped = POwner->loc.zone->navMesh()->findClosestValidPoint(position);
        if (!snapped || distance(position, *snapped) > 2.0f || std::abs(position.y - snapped->y) > 2.0f)
        {
            return false;
        }
        position = *snapped;
        return preservesUrgent(position) && path.ValidPosition(position) && POwner->CanSeeTarget(position) && PTarget->CanSeeTarget(position);
    };

    const auto radii = [&]() -> std::array<float, 6>
    {
        if (desired > 0)
        {
            return { desired, std::max(1.0f, desired - 2.0f), std::min(25.0f, desired + 2.0f), std::max(1.0f, desired - 4.0f), std::min(25.0f, desired + 4.0f), std::max(1.0f, desired - 6.0f) };
        }
        return { 22.0f, 18.0f, coverageRange, 10.0f, 7.0f, 4.0f };
    }();

    std::vector<Candidate> candidates;
    candidates.reserve(36);
    for (const auto radius : radii)
    {
        if (hasAggro)
        {
            break;
        }
        for (const int flank : { -64, 64 })
        {
            for (const int offset : { 0, -12, 12 })
            {
                auto position = nearPosition(PTarget->loc.p, radius, static_cast<float>(flank + offset) * std::numbers::pi_v<float> / 128.0f);
                if (validate(position) && beside(position, PTarget->loc.p, 64))
                {
                    const bool preferredSide = side == 0 ||
                                               (side == 1 && toEntitysLeft(position, PTarget->loc.p, 64)) ||
                                               (side == 2 && toEntitysRight(position, PTarget->loc.p, 64));
                    candidates.push_back(makeCandidate(position, preferredSide));
                }
            }
        }
    }
    std::stable_sort(candidates.begin(), candidates.end(), better);

    std::array<unsigned, 2> seen{};
    std::array<unsigned, 2> probes{};
    for (const auto& candidate : candidates)
    {
        const auto comparison = trust::positioning::compareCoverage(currentCoverage, candidate.coverage, spread);
        if (comparison > 0)
        {
            // Remaining candidates cover fewer priority allies. Rotate the route probes
            // already tried before falling back to the current spot or a coverage move.
            break;
        }
        // Debounce turns, then recover a real flank once the enemy holds its facing.
        const bool turning = m_Tick - m_FlankTurnTime < 6s;
        const bool farFits = desired > 0 || distance(candidate.position, PTarget->loc.p) <= currentRange + 2.5f;
        if (comparison == 0 && m_FlankSettled && path.ValidPosition(POwner->loc.p) &&
            ((sideFits && rangeFits && farFits) || turning))
        {
            return;
        }
        if (candidate.travel <= 1.0f)
        {
            m_FlankSettled = true;
            return;
        }
        const auto flankIndex = [&]() -> unsigned
        {
            if (toEntitysLeft(candidate.position, PTarget->loc.p, 64))
            {
                return 0;
            }
            return 1;
        }();
        if (seen[flankIndex]++ < m_FlankProbeOffset || probes[flankIndex] >= 3)
        {
            continue;
        }
        ++probes[flankIndex];
        if (path.PathTo(candidate.position, PATHFLAG_RUN) && path.IsPathDirect())
        {
            m_FlankSettled     = true;
            m_FlankProbeOffset = 0;
            return;
        }
        path.Clear();
    }
    // Bound route probes and rotate through lower-ranked candidates on later retries.
    m_FlankProbeOffset += 3;
    if (m_FlankProbeOffset >= std::max(seen[0], seen[1]))
    {
        m_FlankProbeOffset = 0;
    }
    m_LastRepositionTime = m_Tick + 3s;

    // Both flanks are blocked. Hold a useful healing position, or recover toward allies.
    if (POwner->GetLocalVar("StPosBlocked") == 0 && actionCoverage.allies > 0)
    {
        return;
    }

    candidates.clear();
    for (const auto* PAlly : allies)
    {
        auto        position = PAlly->loc.p;
        const float span     = distance(POwner->loc.p, position);
        if (span > coverageRange - 1.0f)
        {
            const float fraction = (coverageRange - 1.0f) / span;
            position.x += (POwner->loc.p.x - position.x) * fraction;
            position.z += (POwner->loc.p.z - position.z) * fraction;
        }
        if (validate(position))
        {
            candidates.push_back(makeCandidate(position, false));
        }
    }
    std::stable_sort(candidates.begin(), candidates.end(), better);
    unsigned recoveryProbes = 0;
    for (const auto& candidate : candidates)
    {
        if (trust::positioning::compareCoverage(candidate.coverage, currentCoverage, spread) <= 0)
        {
            continue;
        }
        if (++recoveryProbes > 3)
        {
            break;
        }
        if (path.PathTo(candidate.position, PATHFLAG_RUN) && path.IsPathDirect())
        {
            m_FlankSettled = false;
            return;
        }
        path.Clear();
    }
}

void CTrustController::PathOutToDistance(const CBattleEntity* PTarget, const float amount)
{
    TracyZoneScoped;

    const float currentDistanceToTarget = distance(POwner->loc.p, PTarget->loc.p);
    position_t  target_position         = POwner->loc.p;

    if (GetTopEnmity() == POwner)
    {
        ++m_failedRepositionAttempts;
    }
    else
    {
        m_failedRepositionAttempts = 0;
    }

    // Invalidate position and pick new one (limit: every 3s)
    if ((currentDistanceToTarget < amount - 2.5f || currentDistanceToTarget > amount + 2.5f || !POwner->PAI->PathFind->ValidPosition(POwner->loc.p)) &&
        m_Tick - m_LastRepositionTime > 3s && !m_InTransit)
    {
        std::vector<position_t> positions(5);
        for (auto& position : positions)
        {
            const int        random_angle       = xirand::GetRandomNumber(256);
            const position_t potential_position = {
                PTarget->loc.p.x - (cosf(rotationToRadian(random_angle)) * amount),
                PTarget->loc.p.y,
                PTarget->loc.p.z + (sinf(rotationToRadian(random_angle)) * amount),
                0,
                0,
            };
            position = potential_position;
        }

        bool position_found = false;
        for (auto& potential_position : positions)
        {
            // Validate position
            if (!position_found &&
                POwner->PAI->PathFind->ValidPosition(potential_position) &&
                POwner->CanSeeTarget(potential_position))
            {
                position_found  = true;
                target_position = potential_position;
                m_InTransit     = true;
            }
        }

        m_LastRepositionTime = m_Tick;
    }

    // Get somewhat close to the target destination
    if (distance(POwner->loc.p, target_position) > 2.0f && m_failedRepositionAttempts < 3)
    {
        POwner->PAI->PathFind->PathTo(target_position, PATHFLAG_RUN);
    }
    else
    {
        FaceTarget(PTarget->entityId());
        m_InTransit = false;
    }
}

auto CTrustController::Ability(const EntityId target, uint16 abilityid) -> bool
{
    TracyZoneScoped;

    if (!static_cast<CTrustEntity*>(POwner)->canUseRegisteredAbility(abilityid))
    {
        return false;
    }

    if (POwner->PRecastContainer->HasRecast(xi::RecastType::Ability, static_cast<xi::Recast>(abilityid), 0s))
    {
        return false;
    }

    if (POwner->PAI->CanChangeState())
    {
        return POwner->PAI->Internal_Ability(target, abilityid);
    }

    return false;
}

auto CTrustController::RangedAttack(const EntityId target) -> bool
{
    TracyZoneScoped;

    timer::duration rangedDelay = 10s;
    if (const CItemWeapon* PRange = dynamic_cast<CItemWeapon*>(POwner->m_Weapons[SLOT_RANGED]))
    {
        rangedDelay = std::chrono::milliseconds(PRange->getDelay());
    }

    if (m_Tick - m_LastRangedAttackTime > rangedDelay && !m_InTransit)
    {
        FaceTarget(target);
        if (POwner->PAI->CanChangeState() && POwner->PAI->Internal_RangedAttack(target))
        {
            m_LastRangedAttackTime = m_Tick;
        }
        return true;
    }
    return false;
}

auto CTrustController::Cast(const EntityId target, SpellID spellid) -> bool
{
    TracyZoneScoped;

    const auto* trust = static_cast<CTrustEntity*>(POwner);
    if (trust->trustID() == static_cast<uint32>(SpellID::Kupipi) && !hasSpellAtCurrentLevel(*trust, spellid))
    {
        return false;
    }

    FaceTarget(target);

    if (POwner->PRecastContainer->Has(xi::RecastType::Magic, static_cast<xi::Recast>(spellid)))
    {
        return false;
    }

    auto* PSpell = spell::GetSpell(spellid);

    const auto castTarget = PSpell->getValidTarget() == xi::TargetType::Self ? EntityId(POwner) : target;

    const auto PTarget      = castTarget.resolve<CBattleEntity>();
    const auto PSpellFamily = PSpell->getSpellFamily();
    bool       canCast      = true;

    // clang-format off
    static_cast<CCharEntity*>(POwner->PMaster)->ForPartyWithTrusts(
        [&](const CBattleEntity* PMember)
    {
        if (PMember->objtype == TYPE_TRUST && PMember->PAI->IsCurrentState<CMagicState>())
        {
            const auto MState = static_cast<CMagicState*>(PMember->PAI->GetCurrentState());

            if (MState)
            {
                const auto MSpell       = MState->GetSpell();
                const auto MTarget      = MState->target().resolve();
                const auto MSpellFamily = MSpell->getSpellFamily();
                const auto MSpellID     = MSpell->getID();

                if (PSpell->isBuff())
                {
                    if (PSpellFamily == MSpellFamily && spellid <= MSpellID)
                    {
                        canCast = false;
                    }
                }
                if (PSpell->isCure())
                {
                    if (PTarget && PTarget == MTarget && PTarget->GetHPP() > 50)
                    {
                        canCast = false;
                    }
                }
                if (PSpell->isDebuff())
                {
                    if (PSpellFamily == MSpellFamily && spellid <= MSpellID)
                    {
                        canCast = false;
                    }
                }
                if (PSpell->isNa())
                {
                    if (PSpellFamily == MSpellFamily && spellid == MSpellID)
                    {
                        canCast = false;
                    }
                }
            }
        }
    });
    // clang-format on

    if (!canCast)
    {
        return false;
    }

    return CMobController::Cast(castTarget, spellid);
}

auto CTrustController::GetTopEnmity() const -> CBattleEntity*
{
    TracyZoneScoped;

    CBattleEntity* PEntity = nullptr;
    if (const auto* PMob = dynamic_cast<CMobEntity*>(GetCombatTarget()))
    {
        return PMob->PEnmityContainer->GetHighestEnmity();
    }
    return PEntity;
}

auto CTrustController::GetCombatTarget() const -> CBattleEntity*
{
    if (m_Order != OrderState::None)
    {
        return m_OrderTarget.resolve<CBattleEntity>();
    }
    if (POwner->PMaster)
    {
        return POwner->PMaster->GetBattleTarget();
    }
    return nullptr;
}

auto CTrustController::GetPartyPosition() const -> uint8
{
    TracyZoneScoped;

    const auto& trustList = static_cast<CCharEntity*>(POwner->PMaster)->PTrusts;
    for (std::size_t i = 0; i < trustList.size(); ++i)
    {
        if (trustList.at(i)->id == POwner->id)
        {
            return static_cast<uint8>(i);
        }
    }
    return 0;
}
