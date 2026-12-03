import 'package:flutter/material.dart';


class GlobalSearchScreen extends StatefulWidget {

  const GlobalSearchScreen({
    super.key,
  });


  @override
  State<GlobalSearchScreen> createState() =>
      _GlobalSearchScreenState();

}



class _GlobalSearchScreenState
    extends State<GlobalSearchScreen>{


  final TextEditingController controller =
  TextEditingController();



  bool loading=false;



  @override
  Widget build(BuildContext context){


    return Scaffold(


      appBar: AppBar(

        title: const Text(
          "Search",
        ),

      ),



      body: Padding(

        padding:
        const EdgeInsets.all(16),


        child: Column(


          children:[


            TextField(

              controller:controller,


              decoration:
              InputDecoration(

                hintText:
                "Search students, rooms, fees...",


                prefixIcon:
                const Icon(Icons.search),


                border:
                OutlineInputBorder(

                  borderRadius:
                  BorderRadius.circular(14),

                ),

              ),


              onChanged:(value){


                setState((){});


              },


            ),



            const SizedBox(
              height:20,
            ),



            Expanded(

              child:

              Center(

                child:

                Text(

                  controller.text.isEmpty

                      ?

                  "Start searching"

                      :

                  "No results yet",

                  style:
                  const TextStyle(
                    fontSize:16,
                  ),

                ),

              ),

            ),


          ],


        ),

      ),


    );

  }


}