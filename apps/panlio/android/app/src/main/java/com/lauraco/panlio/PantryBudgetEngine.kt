package com.lauraco.panlio

import kotlinx.serialization.Serializable
@Serializable data class Lot(val qty:String="",val size:String="",val price:String="",val store:String="",val zone:String="",val confirmed:Boolean=false,val confirmedDate:Long=0)
sealed interface Budget {
    data object WithinBudget: Budget
    data object OverBudget: Budget
    data class BudgetIncomplete(val unpricedCount:Int): Budget
}
data class Pack(val net:Rational?,val packs:Long,val cost:Long?,val surplus:Rational)
object PantryBudgetEngine {
    fun quantity(text:String,dimension:String,metric:Boolean):Rational? {
        val value=text.replace(',','.')
        Rational.parse(value)?.let { return it }
        val parsed=IngredientParser.parse(value+" lotmarker",metric)
        return parsed.amount?.takeIf { parsed.name=="lotmarker" && parsed.dimension==dimension && it.valid }
    }
    fun normalized(lot:Lot,dimension:String,metric:Boolean)=lot.copy(
        qty=quantity(lot.qty,dimension,metric)?.toString().orEmpty(),
        size=quantity(lot.size,dimension,metric)?.toString().orEmpty())
    fun purchase(need:Rational?,lot:Lot,deduct:Boolean,optimize:Boolean=true):Pack {
        val stock=if(deduct && lot.confirmed) Rational.parse(lot.qty) ?: Rational.zero else Rational.zero
        if(need==null) return Pack(null,0,null,Rational.zero)
        val net=maxOf(need-stock,Rational.zero)
        if(net==Rational.zero) return Pack(net,0,0,Rational.zero)
        val size=Rational.parse(lot.size) ?: Rational.zero
        val ratio=net/size
        val packs=if(ratio.valid) ratio.ceiling else if(optimize) 0L else 1L
        val cents=Rational.parse(lot.price.replace(',','.'))?.times(Rational(100))?.times(Rational(packs))
        val cost=cents?.takeIf { it.d==java.math.BigInteger.ONE && it.n.signum()>=0 && it.n<10000000000L.toBigInteger() && packs>0 }?.n?.toLong()
        return Pack(net,packs,cost,if(optimize && ratio.valid) size*Rational(packs)-net else Rational.zero)
    }
    fun budget(costs:List<Long?>,cap:Long):Budget {
        val missing=costs.count { it==null }
        return when {
            missing>0 -> Budget.BudgetIncomplete(missing)
            costs.filterNotNull().sum()>cap -> Budget.OverBudget
            else -> Budget.WithinBudget
        }
    }
}
