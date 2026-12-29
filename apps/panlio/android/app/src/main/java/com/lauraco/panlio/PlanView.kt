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

@Composable fun Kitchen.PlanView() {
    Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(4.dp)) {
        for(i in 0..6) {
            val date=LocalDate.ofEpochDay((week+i).toLong())
            Surface(onClick={ day=i },modifier=Modifier.weight(1f),shape=RoundedCornerShape(24.dp),
                color=if(day==i) terra else MaterialTheme.colorScheme.surface,contentColor=if(day==i) Color.White else MaterialTheme.colorScheme.onSurface) {
                Column(Modifier.padding(vertical=9.dp),horizontalAlignment=Alignment.CenterHorizontally) {
                    Text(date.dayOfWeek.getDisplayName(TextStyle.NARROW,Locale.forLanguageTag(w.language)),fontSize=12.sp)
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
    } else MainButton(t("build_list")) { tab=1; milestone(true) }
    slots.forEachIndexed { j,s ->
        val key="$week/$day/$j"
        val meal=w.meals[key]
        Tile {
            Row(verticalAlignment=Alignment.CenterVertically) {
                Text(t(s).uppercase(),Modifier.weight(1f),color=if(isSystemInDarkTheme()) Color(0xFF86CAA7) else sage,fontSize=13.sp,fontWeight=FontWeight.Bold)
                Pill(if(meal==null) "＋" else t("swap")) { picker=key; page="picker" }
            }
            if(meal!=null) {
                val r=w.all.firstOrNull { it.id==meal.recipe }
                if(r!=null) Box(Modifier.clickable { draft=r; page="recipe" }) { Heading(r.title) }
                Strip {
                    listOf(1,2,4,6).forEach { n -> Pill("$n×",meal.scale==n) { update(w.copy(meals=w.meals+(key to meal.copy(scale=n)))) } }
                    Pill("−") { update(w.copy(meals=w.meals-key)) }
                }
            }
        }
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
            Box(Modifier.size(112.dp),contentAlignment=Alignment.Center) {
                Canvas(Modifier.size(102.dp)) {
                    repeat(50) { i ->
                        drawArc(if(rows.isEmpty()) Color.LightGray else if(i+.5f<=fraction*50) sage else terra,
                            i*7.2f-90f,5.3f,false,style=Stroke(10.dp.toPx()))
                    }
                }
                Column(Modifier.width(78.dp),horizontalAlignment=Alignment.CenterHorizontally) {
                    Heading((fraction*100+.5f).toInt().toString()+"%")
                    Text(t("covered"),fontSize=11.sp,lineHeight=12.sp,textAlign=androidx.compose.ui.text.style.TextAlign.Center)
                }
            }
            Column(Modifier.weight(1f),verticalArrangement=Arrangement.spacedBy(5.dp)) {
                Text(t("known"),fontSize=12.sp)
                Heading(money(total))
                LinearProgressIndicator(progress={ if(entered==null) 0f else (total.toFloat()/maxOf(1L,cap)).coerceIn(0f,1f) },color=color,modifier=Modifier.fillMaxWidth())
                if(rows.isNotEmpty() && (entered!=null || state is Budget.BudgetIncomplete)) Text(when(state) {
                    Budget.WithinBudget -> t("within")
                    Budget.OverBudget -> t("over")
                    is Budget.BudgetIncomplete -> t("incomplete")+" · "+state.unpricedCount+" "+t("unpriced")
                },color=color,fontWeight=FontWeight.Bold,fontSize=13.sp)
                Field(t("budget"),w.cap) { update(w.copy(cap=it)) }
            }
        }
    }
}
