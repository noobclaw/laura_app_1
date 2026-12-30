package com.lauraco.panlio

import androidx.compose.runtime.*
import androidx.compose.material3.*
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.graphics.drawscope.Stroke
import java.time.LocalDate
import java.time.format.TextStyle
import java.util.Locale
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.animation.animateColorAsState

@Composable fun Kitchen.PlanView() {
    Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(4.dp)) {
        for(i in 0..6) {
            val date=LocalDate.ofEpochDay((week+i).toLong())
            val background by animateColorAsState(if (day == i) Color(0xFFBE421F) else Color.Transparent,label="day")
            Surface(onClick={ tap(); day=i },modifier=Modifier.weight(1f),shape=RoundedCornerShape(24.dp),
                color=background,contentColor=if(day==i) Color.White else MaterialTheme.colorScheme.onSurface) {
                Column(Modifier.padding(vertical=9.dp),horizontalAlignment=Alignment.CenterHorizontally) {
                    Text(date.dayOfWeek.getDisplayName(TextStyle.SHORT,Locale.forLanguageTag(w.language)),fontSize=12.sp)
                    Text(date.dayOfMonth.toString(),fontWeight=FontWeight.Bold)
                    Row(horizontalArrangement=Arrangement.spacedBy(2.dp)) {
                        for(j in 0..2) {
                            val dot=if("$week/$i/$j" !in w.meals) Color.Gray.copy(alpha=.25f) else if(day==i) Color.White else terra
                            Canvas(Modifier.size(4.dp)) { drawCircle(dot) }
                        }
                    }
                }
            }
        }
    }
    Ledger()
    if(w.weekMeals(week).isEmpty()) Tile {
        Brand()
        MainButton(t("demo")) {
            if(Data.starters.take(3).all { RecipeFilterEngine.allows(it,w.gear,w.exclusions,w.strict) }) {
                update(w.demo(week)); day=0
            } else error="filter_block"
        }
        TextButton(onClick={ tab=2 },modifier=Modifier.fillMaxWidth()) { Text(t("import_recipes")) }
    }
    Row(verticalAlignment=Alignment.CenterVertically) {
        Text(t("plan"),Modifier.weight(1f),fontSize=22.sp,fontWeight=FontWeight.Bold)
        TextButton(onClick={ picker=""; page="picker" }) { Text("+ "+t("add_meal")) }
    }
    val planned = w.weekMeals(week).toSortedMap()
    planned.forEach { (key,meal) ->
        val recipe = w.all.firstOrNull { it.id == meal.recipe }
        if (recipe != null) key(key) { MealCard(key,meal,recipe) }
    }
    if(w.weekMeals(week).isNotEmpty()) Pill(lock("save_week")) { if(gate(Action.save_week)) update(w.saveTemplate(week)) }
    if(w.template.isNotEmpty() || !store.pro) Pill(lock("reuse_week")) { if(gate(Action.reuse_week)) update(w.reuse(week)) }
}
@Composable fun Kitchen.Ledger() {
    val costs=rows.map { inventory.purchase(it,store.pro).cost }
    val total=costs.filterNotNull().sum()
    val entered=Rational.parse(w.cap.replace(',','.'))
    val cap=((entered ?: Rational.zero)*Rational(100)).ceiling
    val state=PantryBudgetEngine.budget(costs,cap)
    val color=if(entered==null) honey else when(state) { Budget.WithinBudget -> sage; Budget.OverBudget -> terra; else -> honey }
    val fraction=rows.sumOf { inventory.coverage(it) }.toFloat()/maxOf(1,rows.size)
    Tile {
        Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(18.dp)) {
            Box(Modifier.size(118.dp),contentAlignment=Alignment.Center) {
                val ready = sage
                val track = trough
                Canvas(Modifier.size(108.dp)) {
                    repeat(50) { i ->
                        drawArc(if(rows.isEmpty()) track else if(i+.5f<=fraction*50) ready else terra,
                            i*7.2f-90f,5.3f,false,style=Stroke(10.dp.toPx()))
                    }
                }
                Column(Modifier.width(78.dp),horizontalAlignment=Alignment.CenterHorizontally) {
                    Heading((fraction*100+.5f).toInt().toString()+"%")
                    Text(t("covered"),fontSize=11.sp,lineHeight=12.sp,textAlign=androidx.compose.ui.text.style.TextAlign.Center)
                }
            }
            Column(Modifier.weight(1f),verticalArrangement=Arrangement.spacedBy(5.dp)) {
                Pill(t("budget")+" · "+(if (entered == null) "—" else money(cap))+" ✎") { page="budget" }
                Text(t("known"),fontSize=12.sp)
                Heading(money(total))
                val progress = if (entered == null) 0f else (total.toFloat()/maxOf(1L,cap)).coerceIn(0f,1f)
                val missing = costs.count { it==null }.toFloat()/maxOf(1,costs.size)
                val track = trough
                Canvas(Modifier.fillMaxWidth().height(9.dp)) {
                    val end = size.width*(1f-missing)
                    drawRect(track)
                    drawRect(color,size=Size(minOf(end,size.width*progress),size.height))
                    clipRect(left=end) {
                        var x = end-size.height
                        while (x < size.width) {
                            drawLine(ochre,Offset(x,size.height),Offset(x+size.height,0f),3.dp.toPx())
                            x += 7.dp.toPx()
                        }
                    }
                }
                if (rows.isNotEmpty()) Badge(when(state) {
                    Budget.WithinBudget -> t(if (entered == null) "incomplete" else "within")
                    Budget.OverBudget -> t(if (entered == null) "incomplete" else "over")
                    is Budget.BudgetIncomplete -> t("incomplete")+" · "+state.unpricedCount+" "+t("unpriced")
                },color)
            }
        }
    }
}

@Composable fun Kitchen.BudgetEditor() {
    var cap by remember { mutableStateOf(w.cap) }
    Field(t("budget"),cap,decimal=true) { cap=it }
    MainButton(t("save"),cap.isBlank() || Rational.parse(cap.replace(',','.')) != null) {
        if (update(w.copy(cap=cap.trim()))) back()
    }
}

fun Kitchen.dayName(index:Int) = LocalDate.ofEpochDay(week.toLong()+index)
    .dayOfWeek.getDisplayName(TextStyle.FULL,Locale.forLanguageTag(w.language))

@Composable private fun Kitchen.MealCard(key:String,meal:Meal,r:Recipe) {
    val parts=key.split("/")
    var scaling by remember { mutableStateOf(false) }
    var options by remember { mutableStateOf(false) }
    Tile {
        Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(6.dp)) {
            Box(Modifier.size(9.dp).background(recipeColor(r),RoundedCornerShape(50)))
            Column(Modifier.weight(1f).clickable { draft=r; page="recipe" }) {
                Text(dayName(parts[1].toInt())+" · "+t(slots[parts[2].toInt()])+" · "+time(r),fontSize=12.sp,lineHeight=15.sp)
                Text(r.titleIn(w.language),fontFamily=inter,fontWeight=FontWeight.Bold)
            }
            Box {
                val count=Rational(r.servings.toLong())
                Pill(serves(meal.portions*count)+" ⌄") { scaling=true }
                DropdownMenu(expanded=scaling,onDismissRequest={ scaling=false }) {
                    Meal.halves.forEach { n ->
                        val scale=Rational(n.toLong(),2)*Rational(1)
                        val label=CulinaryUnitFormatter.number(scale)+"× · "+serves(scale*count)
                        DropdownMenuItem(text={ Text(label) },onClick={
                            val change=Meal(r.id,scale.n.toInt(),scale.d.toInt())
                            update(w.copy(meals=w.meals+(key to change)))
                            scaling=false
                        })
                    }
                }
            }
            Box {
                IconButton(onClick={ options=true }) { Text("•••") }
                DropdownMenu(expanded=options,onDismissRequest={ options=false }) {
                    DropdownMenuItem(text={ Text(t("swap")) },onClick={ picker=key; page="picker" })
                    DropdownMenuItem(text={ Text(t("remove_item")) },onClick={ update(w.copy(meals=w.meals-key)) })
                }
            }
        }
    }
}
