#include "global.h"
#include "constants/pokemon.h"
#include "pokemon_summary_stats.h"

/* Nature table column order: Attack, Defense, Speed, Sp. Attack, Sp. Defense.
 * Rows follow the Gen III nature order from Hardy through Quirky.
 */
static const s8 sNatureModifiers[25][5] =
{
    { 0,  0,  0,  0,  0}, /* Hardy */
    { 1, -1,  0,  0,  0}, /* Lonely */
    { 1,  0, -1,  0,  0}, /* Brave */
    { 1,  0,  0, -1,  0}, /* Adamant */
    { 1,  0,  0,  0, -1}, /* Naughty */
    {-1,  1,  0,  0,  0}, /* Bold */
    { 0,  0,  0,  0,  0}, /* Docile */
    { 0,  1, -1,  0,  0}, /* Relaxed */
    { 0,  1,  0, -1,  0}, /* Impish */
    { 0,  1,  0,  0, -1}, /* Lax */
    {-1,  0,  1,  0,  0}, /* Timid */
    { 0, -1,  1,  0,  0}, /* Hasty */
    { 0,  0,  0,  0,  0}, /* Serious */
    { 0,  0,  1, -1,  0}, /* Jolly */
    { 0,  0,  1,  0, -1}, /* Naive */
    {-1,  0,  0,  1,  0}, /* Modest */
    { 0, -1,  0,  1,  0}, /* Mild */
    { 0,  0, -1,  1,  0}, /* Quiet */
    { 0,  0,  0,  0,  0}, /* Bashful */
    { 0,  0,  0,  1, -1}, /* Rash */
    {-1,  0,  0,  0,  1}, /* Calm */
    { 0, -1,  0,  0,  1}, /* Gentle */
    { 0,  0, -1,  0,  1}, /* Sassy */
    { 0,  0,  0, -1,  1}, /* Careful */
    { 0,  0,  0,  0,  0}  /* Quirky */
};

/* Visual order: HP, Attack, Defense, Sp. Attack, Sp. Defense, Speed. */
static const s8 sVisualStatToNatureColumn[SUMMARY_STAT_COUNT] =
{
    -1, 0, 1, 3, 4, 2
};

static const u8 sEvDataIds[SUMMARY_STAT_COUNT] =
{
    MON_DATA_HP_EV,
    MON_DATA_ATK_EV,
    MON_DATA_DEF_EV,
    MON_DATA_SPATK_EV,
    MON_DATA_SPDEF_EV,
    MON_DATA_SPEED_EV
};

static const u8 sIvDataIds[SUMMARY_STAT_COUNT] =
{
    MON_DATA_HP_IV,
    MON_DATA_ATK_IV,
    MON_DATA_DEF_IV,
    MON_DATA_SPATK_IV,
    MON_DATA_SPDEF_IV,
    MON_DATA_SPEED_IV
};

/* SpeciesInfo storage order differs from visual order at the last three stats. */
static const u8 sVisualStatToSpeciesInfoIndex[SUMMARY_STAT_COUNT] =
{
    0, 1, 2, 4, 5, 3
};

s8 GetSummaryNatureModifier(u8 nature, enum PokemonSummaryStat stat)
{
    s8 column;

    if (nature >= 25 || stat < SUMMARY_STAT_HP || stat >= SUMMARY_STAT_COUNT)
        return 0;

    column = sVisualStatToNatureColumn[stat];
    if (column < 0)
        return 0;

    return sNatureModifiers[nature][(u8)column];
}

u8 GetSummaryMonDataId(enum PokemonSummaryStat stat, enum PokemonSummaryDataKind kind)
{
    if (stat < SUMMARY_STAT_HP || stat >= SUMMARY_STAT_COUNT)
        return 0xFF;

    if (kind == SUMMARY_DATA_EV)
        return sEvDataIds[stat];
    if (kind == SUMMARY_DATA_IV)
        return sIvDataIds[stat];

    return 0xFF;
}

u8 GetSummaryBaseStat(const u8 speciesBaseStats[6], enum PokemonSummaryStat stat)
{
    if (speciesBaseStats == NULL || stat < SUMMARY_STAT_HP || stat >= SUMMARY_STAT_COUNT)
        return 0;

    return speciesBaseStats[sVisualStatToSpeciesInfoIndex[stat]];
}

u16 GetSummaryBaseStatTotal(const u8 speciesBaseStats[6])
{
    u16 total = 0;
    u8 i;

    if (speciesBaseStats == NULL)
        return 0;

    for (i = 0; i < 6; ++i)
        total += speciesBaseStats[i];

    return total;
}
