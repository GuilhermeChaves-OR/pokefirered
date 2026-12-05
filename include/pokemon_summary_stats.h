#ifndef GUARD_POKEMON_SUMMARY_STATS_H
#define GUARD_POKEMON_SUMMARY_STATS_H

#include "global.h"

enum PokemonSummaryStat
{
    SUMMARY_STAT_HP = 0,
    SUMMARY_STAT_ATTACK,
    SUMMARY_STAT_DEFENSE,
    SUMMARY_STAT_SP_ATTACK,
    SUMMARY_STAT_SP_DEFENSE,
    SUMMARY_STAT_SPEED,
    SUMMARY_STAT_COUNT
};

enum PokemonSummaryDataKind
{
    SUMMARY_DATA_EV = 0,
    SUMMARY_DATA_IV = 1
};

/* Returns -1 (lowered), 0 (neutral), or +1 (raised) by nature. */
s8 GetSummaryNatureModifier(u8 nature, enum PokemonSummaryStat stat);

/* Returns the MON_DATA_* identifier, or 0xFF for invalid input. */
u8 GetSummaryMonDataId(enum PokemonSummaryStat stat, enum PokemonSummaryDataKind kind);

/* Reads Base Stats from SpeciesInfo storage order:
 * HP, Attack, Defense, Speed, Sp. Attack, Sp. Defense.
 */
u8 GetSummaryBaseStat(const u8 speciesBaseStats[6], enum PokemonSummaryStat stat);
u16 GetSummaryBaseStatTotal(const u8 speciesBaseStats[6]);

#endif // GUARD_POKEMON_SUMMARY_STATS_H
