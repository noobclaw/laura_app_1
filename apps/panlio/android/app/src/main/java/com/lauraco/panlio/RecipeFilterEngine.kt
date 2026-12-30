package com.lauraco.panlio

import kotlinx.serialization.Serializable
import java.util.UUID

val appliances = "stovetop oven air_fryer microwave slow_cooker instant_pot blender grill one_pot".split(" ")
@Serializable data class Recipe(val id:String=UUID.randomUUID().toString(),val title:String="",val category:String="",val prepMinutes:Int=0,val cookMinutes:Int=0,val servings:Int=1,
    val equipment:List<String> = emptyList(),val allergenTags:List<String> = emptyList(),val ingredients:List<String> = emptyList(),val directions:List<String> = emptyList(),val unverified:Boolean?=null,val adaptedFrom:String?=null,
    val titles:Map<String,String>?=null) {
    fun titleIn(language:String) = titles?.get(language) ?: title
    fun ingredientIn(raw:String,language:String):String {
        if (titles==null || language=="en") return raw
        val line=IngredientParser.parse(raw)
        val name=Data.catalog.displayNames[language]?.get(line.name) ?: return raw
        return line.quantity(language)+" "+name
    }
    val valid get() = title.isNotBlank() && ingredients.any { it.isNotBlank() } && directions.any { it.isNotBlank() } && servings>0
}
enum class MatchState { Excluded, Unknown, Matched }
object RecipeFilterEngine {
    fun tag(r:Recipe,excluded:Set<String>): MatchState {
        var unknown=r.unverified==true
        if(r.allergenTags.any { it in excluded }) return MatchState.Excluded
        for(raw in r.ingredients) {
            val line=IngredientParser.parse(raw)
            if(line.name in excluded || line.item?.allergenTags?.any { it in excluded }==true) return MatchState.Excluded
            if (line.item == null) {
                unknown = true
                val words = raw.lowercase().split(Regex("""[^\p{L}]+""")).toSet()
                if (excluded.any { key ->
                    Data.catalog.allergenWords[key]?.split(" ")?.any { it in words } == true
                }) return MatchState.Excluded
            }
        }
        return if(unknown) MatchState.Unknown else MatchState.Matched
    }
    fun allows(r:Recipe,gear:Set<String>,excluded:Set<String>,strict:Boolean):Boolean {
        val state=tag(r,excluded)
        return gear.containsAll(r.equipment) && state!=MatchState.Excluded && (!strict || state==MatchState.Matched)
    }
}
